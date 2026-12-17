import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/config/app_env.dart';
import '../application/session_provider.dart';

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KsSpacing.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (AppEnv.isDemo)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Chip(
                    label: Text('DEMO · fictional data · local emulators'),
                  ),
                ),
              const Spacer(),
              const Icon(
                Icons.volunteer_activism,
                size: 64,
                color: KsColors.green,
              ),
              const SizedBox(height: 16),
              Text('KhanaShare', style: textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                'Rescue surplus food at fair local prices and coordinate safe event & charity food distribution across Islamabad & Rawalpindi.',
                style: textTheme.bodyLarge,
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => context.push('/auth/phone'),
                child: const Text('Sign in / Register with Phone'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () {
                  ref.read(sessionProvider.notifier).enterGuestMode();
                  context.go('/home');
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(
                    KsSpacing.minTouch,
                    KsSpacing.minTouch,
                  ),
                ),
                child: const Text('Browse as Guest'),
              ),
              const SizedBox(height: 16),
              Text(
                'By continuing you agree to our Terms of Use & Privacy Policy. Phone verification uses Firebase SMS OTP.',
                style: textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
