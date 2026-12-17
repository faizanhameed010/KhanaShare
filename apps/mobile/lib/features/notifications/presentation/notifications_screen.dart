import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/firebase_bootstrap.dart';
import '../../../app/theme.dart';
import '../../auth/application/session_provider.dart';

final notificationsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      final uid = ref.watch(sessionProvider).value?.profile?.uid;
      if (uid == null) return const Stream.empty();
      return FirebaseFirestore.instance
          .collection('notifications')
          .doc(uid)
          .collection('items')
          .orderBy('createdAt', descending: true)
          .limit(30)
          .snapshots()
          .map(
            (snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList(),
          );
    });

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(child: Text('No notifications yet.'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(KsSpacing.gutter),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final n = items[i];
              final isRead = n['readAt'] != null;
              return Card(
                child: ListTile(
                  leading: Icon(
                    n['type'] == 'SAFETY_RECALL'
                        ? Icons.warning
                        : Icons.notifications,
                    color: n['type'] == 'SAFETY_RECALL'
                        ? KsColors.danger
                        : KsColors.green,
                  ),
                  title: Text('${n['type']}'),
                  subtitle: Text('${n['safePayload'] ?? ''}'),
                  trailing: isRead
                      ? const Icon(Icons.done_all, size: 18)
                      : TextButton(
                          onPressed: () =>
                              FirebaseFunctions.instanceFor(
                                    region: functionsRegion,
                                  )
                                  .httpsCallable('markNotificationRead')
                                  .call<Map<String, dynamic>>({
                                    'notificationId': n['id'],
                                  }),
                          child: const Text('Mark Read'),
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
