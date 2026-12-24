import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../application/session_provider.dart';
import '../data/identity_service.dart';

class ProviderButtons extends ConsumerStatefulWidget {
  const ProviderButtons({super.key, this.linking = false});
  final bool linking;
  @override
  ConsumerState<ProviderButtons> createState() => _ProviderButtonsState();
}

class _ProviderButtonsState extends ConsumerState<ProviderButtons> {
  bool _busy = false;
  String? _error;

  Future<void> _use(LoginMethod method) async {
    final user = ref.read(authRepositoryProvider).currentUser;
    if (widget.linking && user == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await IdentityService.authenticate(
        method,
        linkTo: widget.linking ? user : null,
      );
      if (!mounted) return;
      if (widget.linking) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${method.label} linked. You can use it to sign in.'),
          ),
        );
      } else if (result.user?.phoneNumber == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Google verified! Link your Pakistani phone number once to finish setup.',
            ),
          ),
        );
        context.push('/auth/phone');
      } else {
        ref.read(guestModeProvider.notifier).setGuest(false);
        await ref.read(sessionProvider.notifier).refreshSession();
        if (mounted && ref.read(sessionProvider).hasError) {
          _error = 'Unable to load your profile. Check your connection.';
        }
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'credential-already-in-use' ||
          e.code == 'account-exists-with-different-credential') {
        _error = 'This sign-in belongs to another account. Use the original login method.';
      } else {
        _error =
            'Could not complete ${method.label} verification. Please try again.';
      }
    } catch (_) {
      _error = 'Sign-in did not finish. You can retry or use your phone.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (LoginMethod.enabled.isEmpty) return const SizedBox.shrink();
    final providers =
        ref.watch(authRepositoryProvider).currentUser?.providerData ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.linking)
          const Text(
            'Link a second sign-in method to keep access if you lose your phone.',
          ),
        for (final method in LoginMethod.enabled)
          if (widget.linking && providers.any((p) => p.providerId == method.id))
            ListTile(
              leading: const Icon(Icons.check_circle_outline),
              title: Text('${method.label} linked'),
            )
          else
            OutlinedButton(
              onPressed: _busy ? null : () => _use(method),
              child: Text(
                '${widget.linking ? "Link" : "Continue with"} ${method.label}',
              ),
            ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
