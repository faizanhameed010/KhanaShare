import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/validation/pk_phone.dart';
import '../application/session_provider.dart';

class PhoneAuthScreen extends ConsumerStatefulWidget {
  const PhoneAuthScreen({super.key});

  @override
  ConsumerState<PhoneAuthScreen> createState() => _PhoneAuthScreenState();
}

class _PhoneAuthScreenState extends ConsumerState<PhoneAuthScreen> {
  final _phoneCtrl = TextEditingController(text: '+92');
  final _otpCtrl = TextEditingController();
  bool _consentAccepted = false;
  bool _busy = false;
  String? _verificationId;
  int? _resendToken;
  int _cooldown = 0;
  Timer? _timer;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    _phoneCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_cooldown <= 1) {
        t.cancel();
        setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown--);
      }
    });
  }

  Future<void> _sendOtp() async {
    final normalized = normalizePkMobile(_phoneCtrl.text);
    if (normalized == null) {
      setState(
        () => _error = 'Enter a valid Pakistani mobile number (03XXXXXXXXX or +923XXXXXXXXX).',
      );
      return;
    }
    if (!_consentAccepted) {
      setState(
        () => _error =
            'Please accept SMS verification & privacy terms to continue.',
      );
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    await ref
        .read(authRepositoryProvider)
        .verifyPhoneNumber(
          phoneE164: normalized,
          forceResendingToken: _resendToken,
          onCodeSent: (verId, resendToken) {
            if (!mounted) return;
            setState(() {
              _verificationId = verId;
              _resendToken = resendToken;
              _busy = false;
            });
            _startCooldown();
          },
          onAutoVerified: (cred) async {
            try {
              await ref.read(authRepositoryProvider).signInWithCredential(cred);
              await _finishSignIn();
            } catch (e) {
              if (!mounted) return;
              setState(() {
                _busy = false;
                _error =
                    'Auto-verification failed. Please enter the 6-digit code.';
              });
            }
          },
          onFailed: (e) {
            if (!mounted) return;
            setState(() {
              _busy = false;
              _error = e.message ?? 'Verification failed (${e.code}).';
            });
          },
        );
  }

  Future<void> _verifyOtp() async {
    final code = _otpCtrl.text.trim();
    if (_verificationId == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'Enter the 6-digit SMS code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .signInWithSmsCode(_verificationId!, code);
      await _finishSignIn();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.code == 'invalid-verification-code'
            ? 'Invalid or expired OTP. Please check and try again.'
            : (e.message ?? 'Sign-in failed (${e.code}).');
      });
    }
  }

  Future<void> _finishSignIn() async {
    ref.read(guestModeProvider.notifier).setGuest(false);
    await ref.read(sessionProvider.notifier).refreshSession();
    if (!mounted) return;
    final ctx = ref.read(sessionProvider).value;
    if (ctx?.profile?.displayName == 'KhanaShare User') {
      context.go('/auth/onboarding');
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final awaitingOtp = _verificationId != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Phone Sign In')),
      body: Padding(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              awaitingOtp
                  ? 'Enter the 6-digit SMS code sent to ${_phoneCtrl.text}'
                  : 'Enter your Pakistani mobile number (+92). One account per mobile number.',
            ),
            const SizedBox(height: 16),
            if (!awaitingOtp) ...[
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Mobile Number',
                  hintText: '03001234567 or +923001234567',
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: _consentAccepted,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _consentAccepted = v ?? false),
                title: const Text(
                  'I consent to receive an SMS OTP and accept the Terms & Privacy Policy.',
                ),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
            ] else ...[
              TextField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(
                  labelText: '6-digit OTP',
                  hintText: '123456',
                ),
              ),
              TextButton(
                onPressed: (_busy || _cooldown > 0) ? null : _sendOtp,
                child: Text(
                  _cooldown > 0 ? 'Resend in ${_cooldown}s' : 'Resend OTP',
                ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _verificationId = null;
                        _otpCtrl.clear();
                        _error = null;
                      }),
                child: const Text('Change phone number'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: KsColors.danger)),
            ],
            const Spacer(),
            FilledButton(
              onPressed: _busy ? null : (awaitingOtp ? _verifyOtp : _sendOtp),
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(awaitingOtp ? 'Verify & Continue' : 'Send OTP'),
            ),
          ],
        ),
      ),
    );
  }
}
