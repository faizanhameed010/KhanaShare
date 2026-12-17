import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../organizations/data/application_repository.dart';

final adminPendingAppsProvider =
    StreamProvider.autoDispose<List<OrgApplicationSummary>>((ref) {
      return ref
          .watch(applicationRepositoryProvider)
          .watchPendingApplicationsForAdmin();
    });

class AdminReviewScreen extends ConsumerWidget {
  const AdminReviewScreen({super.key});

  Future<void> _decide(
    BuildContext context,
    WidgetRef ref,
    OrgApplicationSummary app,
    String decision,
  ) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$decision: ${app.displayName}'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Reason (required)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (reason == null || reason.length < 3) return;
    try {
      await ref
          .read(applicationRepositoryProvider)
          .reviewApplication(
            appId: app.id,
            decision: decision,
            reason: reason,
            expectedVersion: app.version,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Application $decision completed.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Action failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingAsync = ref.watch(adminPendingAppsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Admin · Review Queue')),
      body: pendingAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading queue: $e')),
        data: (apps) {
          if (apps.isEmpty) {
            return const Center(
              child: Text('No pending applications in queue.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(KsSpacing.gutter),
            itemCount: apps.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final app = apps[index];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${app.displayName} · ${app.requestedOrgType}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Location: ${app.cityId} / ${app.areaId} · Status: ${app.status}',
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(
                            onPressed: () =>
                                _decide(context, ref, app, 'APPROVE'),
                            child: const Text('Approve'),
                          ),
                          OutlinedButton(
                            onPressed: () =>
                                _decide(context, ref, app, 'REQUEST_CHANGES'),
                            child: const Text('Request Changes'),
                          ),
                          TextButton(
                            onPressed: () =>
                                _decide(context, ref, app, 'REJECT'),
                            child: const Text(
                              'Reject',
                              style: TextStyle(color: KsColors.danger),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
