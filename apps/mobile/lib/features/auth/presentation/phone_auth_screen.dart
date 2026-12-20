import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/config/app_env.dart';
import '../data/demo_otp.dart';
import '../../../core/validation/pk_phone.dart';
import '../application/session_provider.dart';

class PhoneAuthScreen extends ConsumerStatefulWidget {
  const PhoneAuthScreen({super.key, this.changeNumber = false});
  final bool changeNumber;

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
  int _attempt = 0;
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

  Future<void> _fillDemoCode(String phone, String id) async {
    final code = await demoOtp(phone, id);
    if (!mounted ||
        _busy ||
        id != _verificationId ||
        code == null ||
        _otpCtrl.text.isNotEmpty) {
      return;
    }
    _otpCtrl.text = code;
  }

  Future<void> _changeNumber(PhoneAuthCredential credential) async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null ||
        user.uid != ref.read(sessionProvider).value?.profile?.uid) {
      return;
    }
    await user.updatePhoneNumber(credential);
    if (!mounted) return;
    await ref.read(sessionProvider.notifier).refreshSession();
    if (mounted) context.go('/home');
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

    final attempt = ++_attempt;
    try {
      await ref
          .read(authRepositoryProvider)
          .verifyPhoneNumber(
            phoneE164: normalized,
            forceResendingToken: _resendToken,
            onCodeSent: (verId, resendToken) {
              if (!mounted || attempt != _attempt) return;
              setState(() {
                _otpCtrl.clear();
                _verificationId = verId;
                _resendToken = resendToken;
                _busy = false;
              });
              _startCooldown();
              if (AppEnv.isDemo) unawaited(_fillDemoCode(normalized, verId));
            },
            onAutoVerified: (cred) async {
              if (!mounted || attempt != _attempt) return;
              try {
                if (widget.changeNumber) return await _changeNumber(cred);
                await ref
                    .read(authRepositoryProvider)
                    .signInWithCredential(cred);
                await _finishSignIn();
              } catch (e) {
                if (!mounted || attempt != _attempt) return;
                setState(() {
                  _busy = false;
                  _error = 'Sign-in failed: $e';
                });
              }
            },
            onFailed: (e) {
              if (!mounted || attempt != _attempt) return;
              setState(() {
                _busy = false;
                _error = e.message ?? 'Verification failed (${e.code}).';
              });
            },
          );
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              'Unable to send a code. Check your connection and try again.';
        });
      }
    }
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
      if (widget.changeNumber) {
        return await _changeNumber(
          PhoneAuthProvider.credential(
            verificationId: _verificationId!,
            smsCode: code,
          ),
        );
      }
      await ref
          .read(authRepositoryProvider)
          .signInWithSmsCode(_verificationId!, code);
      await _finishSignIn();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      if (widget.changeNumber && e.code == 'requires-recent-login') {
        setState(() {
          _busy = false;
          _error = 'Sign out and sign back in before changing your number.';
        });
        return;
      }
      if (!widget.changeNumber && e.code == 'credential-already-in-use') {
        await ref.read(authRepositoryProvider).signOut();
        if (!mounted) return;
        setState(() {
          _busy = false;
          _verificationId = null;
          _resendToken = null;
          _error = 'That number already has an account. Request a new code, sign in with your phone, then link your provider in Account.';
        });
        return;
      }
      setState(() {
        _busy = false;
        _error = e.code == 'invalid-verification-code'
            ? 'Invalid or expired OTP. Please check and try again.'
            : (e.message ?? 'Sign-in failed (${e.code}).');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not complete sign-in: $e';
      });
    }
  }

  Future<void> _finishSignIn() async {
    if (!mounted) return;
    ref.read(guestModeProvider.notifier).setGuest(false);
    await ref.read(sessionProvider.notifier).refreshSession();
    if (!mounted) return;
    final session = ref.read(sessionProvider);
    if (session.hasError) {
      setState(() {
        _busy = false;
        _error = 'Profile setup failed: ${session.error}';
      });
      return;
    }
    final ctx = session.value;
    final profile = ctx?.profile;
    final isBrandNewSignUp =
        profile != null &&
        !profile.profileCompleted &&
        profile.displayName == 'KhanaShare User';
    if (isBrandNewSignUp) {
      context.go('/auth/onboarding');
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final awaitingOtp = _verificationId != null;
    final user = ref.watch(authRepositoryProvider).currentUser;
    final linking = user != null && user.phoneNumber == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.changeNumber ? 'Verify new number' : 'Phone Sign In',
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (linking)
              ListTile(
                title: const Text(
                  'Verify a number to finish linking this account.',
                ),
                trailing: TextButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          await ref.read(authRepositoryProvider).signOut();
                          if (context.mounted) context.go('/welcome');
                        },
                  child: const Text('Cancel'),
                ),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      awaitingOtp
                          ? 'Verify 6-digit OTP'
                          : 'Enter your mobile number',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      awaitingOtp
                          ? AppEnv.isDemo
                                ? 'Demo mode fills in the current emulator code. If blank, use the latest code from Firebase Auth Emulator.'
                                : 'Enter the SMS verification code sent to ${_phoneCtrl.text}.'
                          : 'Pakistani mobile numbers (+923XXXXXXXXX or 03XXXXXXXXX). One account per number.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    if (!awaitingOtp) ...[
                      TextField(
                        controller: _phoneCtrl,
                        enabled: !_busy,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Mobile Number',
                          hintText: '+923001110001',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      CheckboxListTile(
                        value: _consentAccepted,
                        onChanged: _busy
                            ? null
                            : (v) =>
                                  setState(() => _consentAccepted = v ?? false),
                        title: const Text(
                          'I consent to SMS OTP verification and accept the Terms & Privacy Policy.',
                          style: TextStyle(fontSize: 13),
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
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                      ),
                      Row(
                        children: [
                          TextButton(
                            onPressed: (_busy || _cooldown > 0)
                                ? null
                                : _sendOtp,
                            child: Text(
                              _cooldown > 0
                                  ? 'Resend in ${_cooldown}s'
                                  : 'Resend OTP',
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                    _attempt++;
                                    _verificationId = null;
                                    _resendToken = null;
                                    _otpCtrl.clear();
                                    _error = null;
                                  }),
                            child: const Text('Change number'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: KsColors.dangerBg,
                  borderRadius: BorderRadius.circular(KsSpacing.radiusSm),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(color: KsColors.danger),
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : (awaitingOtp ? _verifyOtp : _sendOtp),
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(awaitingOtp ? 'Verify & Continue' : 'Send OTP'),
            ),
          ],
        ),
      ),
    );
  }
}
