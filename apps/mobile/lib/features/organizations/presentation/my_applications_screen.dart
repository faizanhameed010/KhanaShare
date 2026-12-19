import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../auth/application/session_provider.dart';
import '../data/application_repository.dart';

final myApplicationsProvider =
    StreamProvider.autoDispose<List<OrgApplicationSummary>>((ref) {
      final uid = ref.watch(sessionProvider).value?.profile?.uid;
      if (uid == null) return const Stream.empty();
      return ref.watch(applicationRepositoryProvider).watchMyApplications(uid);
    });

class MyApplicationsScreen extends ConsumerWidget {
  const MyApplicationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appsAsync = ref.watch(myApplicationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Applications'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'New Application',
            onPressed: () => context.push('/account/register-org'),
          ),
        ],
      ),
      body: appsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading applications: $e')),
        data: (apps) {
          if (apps.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(KsSpacing.gutter),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('No applications yet.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => context.push('/account/register-org'),
                      child: const Text('Register Business / Charity'),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(KsSpacing.gutter),
            itemCount: apps.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final app = apps[index];
              final canWithdraw = [
                'SUBMITTED',
                'UNDER_REVIEW',
                'NEEDS_CHANGES',
              ].contains(app.status);
              return Card(
                child: ListTile(
                  onTap: app.status == 'NEEDS_CHANGES'
                      ? () => context.push('/account/register-org', extra: app)
                      : null,
                  title: Text('${app.displayName} (${app.requestedOrgType})'),
                  subtitle: Text(
                    app.userFacingReason != null
                        ? 'Status: ${app.status}${app.status == 'NEEDS_CHANGES' ? ' · Tap to revise' : ''}\nReason: ${app.userFacingReason}'
                        : 'Status: ${app.status}',
                  ),
                  trailing: canWithdraw
                      ? TextButton(
                          onPressed: () => ref
                              .read(applicationRepositoryProvider)
                              .withdrawApplication(app.id, app.version),
                          child: const Text('Withdraw'),
                        )
                      : null,
                ),
              );
            },
          );
        },
      ),
    );
  }
}
