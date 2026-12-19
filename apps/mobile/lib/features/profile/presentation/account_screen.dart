import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../app/firebase_bootstrap.dart';
import '../../../app/theme.dart';
import '../../auth/presentation/provider_buttons.dart';
import 'profile_avatar.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/application/session_provider.dart';
import '../../auth/domain/auth_context.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Request account deletion?'),
        content: const Text(
          'You will be signed out and account access will stop while your request is pending. This does not cancel reservations. Complete or cancel pickups first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep account'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Request deletion'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await appFunctions.httpsCallable('requestDeletion').call({
        'requestId': const Uuid().v4(),
      });
      if (context.mounted) await ref.read(sessionProvider.notifier).signOut();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not confirm the request. Refresh your account and retry.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final dash = ref.watch(dashboardSelectionProvider);

    if (session == null || !session.isAuthenticated) {
      return Padding(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Guest Mode',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Sign in with your Pakistani mobile number to reserve food, donate, or register an organization.',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go('/auth/phone'),
              child: const Text('Sign in with Phone'),
            ),
          ],
        ),
      );
    }

    final profile = session.profile!;
    final locale = ref.watch(localeProvider);
    final l10n = AppLocalizations.of(context);
    return ListView(
      padding: const EdgeInsets.all(KsSpacing.gutter),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => context.push('/account/edit'),
                  child: ProfileAvatar.fromId(profile.avatarId).picture(),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.displayName,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${profile.cityId.toUpperCase()} · ${profile.areaId.toUpperCase()}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit profile',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => context.push('/account/edit'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: Text(l10n?.notifications ?? 'Notifications'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/notifications'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.language),
                title: Text(l10n?.language ?? 'Language'),
                subtitle: Text(
                  locale.languageCode == 'ur' ? 'اردو (RTL)' : 'English',
                ),
                trailing: Switch(
                  value: locale.languageCode == 'ur',
                  onChanged: (isUr) async {
                    try {
                      await ref
                          .read(authRepositoryProvider)
                          .updateProfile(locale: isUr ? 'ur' : 'en');
                      if (context.mounted) {
                        await ref
                            .read(sessionProvider.notifier)
                            .refreshSession();
                      }
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not save your language. Try again.',
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Organizations & Applications',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.assignment),
                title: const Text('My Applications'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/account/applications'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.storefront),
                title: const Text('Register a Business or Charity'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/account/register-org'),
              ),
            ],
          ),
        ),
        if (session.memberships.isNotEmpty || session.isAdmin) ...[
          const SizedBox(height: 16),
          Text(
            'Switch Dashboard',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.shopping_bag),
                  title: const Text('Consumer Mode'),
                  trailing: dash.kind == DashboardKind.consumer
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () {
                    ref
                        .read(dashboardSelectionProvider.notifier)
                        .select(const DashboardSelection.consumer());
                  },
                ),
                for (final m in session.memberships) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.business),
                    title: Text(m.orgName),
                    subtitle: Text('${m.orgType} · ${m.memberRole}'),
                    trailing:
                        dash.kind == DashboardKind.organization &&
                            dash.orgId == m.orgId
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () {
                      ref
                          .read(dashboardSelectionProvider.notifier)
                          .select(DashboardSelection.organization(m.orgId));
                    },
                  ),
                ],
                if (session.isAdmin) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.admin_panel_settings,
                      color: KsColors.green,
                    ),
                    title: const Text('Management (Admin)'),
                    subtitle: Text(session.adminAccess.capabilities.join(', ')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      ref
                          .read(dashboardSelectionProvider.notifier)
                          .select(const DashboardSelection.admin());
                      context.push('/admin/review');
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        const ProviderButtons(linking: true),
        ListTile(
          leading: const Icon(Icons.phone_android),
          title: const Text('Change verified phone number'),
          onTap: () => context.push('/account/phone'),
        ),
        ListTile(
          leading: const Icon(Icons.refresh),
          title: const Text('Refresh dashboard access'),
          onTap: () => ref.read(sessionProvider.notifier).refreshSession(),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            await ref.read(sessionProvider.notifier).signOut();
            if (context.mounted) context.go('/welcome');
          },
          icon: const Icon(Icons.logout),
          label: const Text('Sign Out'),
        ),
        TextButton(
          onPressed: () => _delete(context, ref),
          child: const Text(
            'Request account deletion',
            style: TextStyle(color: KsColors.danger),
          ),
        ),
      ],
    );
  }
}
