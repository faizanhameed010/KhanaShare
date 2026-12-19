import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/config/app_env.dart';
import '../../../shared/widgets/status_pill.dart';
import 'provider_buttons.dart';
import '../application/session_provider.dart';

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(KsSpacing.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (AppEnv.isDemo)
                const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: StatusPill(
                    label: 'DEMO · Fictional data · Local emulators',
                    color: KsColors.amber,
                    backgroundColor: KsColors.amberBg,
                    icon: Icons.science_outlined,
                  ),
                ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [KsColors.green, KsColors.greenDark],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.volunteer_activism,
                        size: 36,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'KhanaShare',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Find affordable food nearby or share extra meals with your community.',
                      style: textTheme.bodyLarge?.copyWith(
                        color: Colors.white.withValues(alpha: 0.92),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const _FeatureRow(
                icon: Icons.storefront_outlined,
                title: 'Restaurants, Groceries & Produce',
                subtitle: 'Verified batches with clear safety cutoffs & cash on pickup.',
              ),
              const SizedBox(height: 8),
              const _FeatureRow(
                icon: Icons.diversity_1_outlined,
                title: 'Event & Welfare Distribution',
                subtitle: 'Direct free claims or verified charity collection.',
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => context.push('/auth/phone'),
                icon: const Icon(Icons.phone_android),
                label: const Text('Sign in / Register with Phone'),
              ),
              const SizedBox(height: 10),
              const ProviderButtons(),
              OutlinedButton(
                onPressed: () {
                  ref.read(sessionProvider.notifier).enterGuestMode();
                  context.go('/home');
                },
                child: const Text('Browse as Guest'),
              ),
              const SizedBox(height: 12),
              Text(
                'New here? Verify your phone to create an account. Returning users can also use a linked sign-in method.',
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

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: KsColors.greenLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: KsColors.green, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
