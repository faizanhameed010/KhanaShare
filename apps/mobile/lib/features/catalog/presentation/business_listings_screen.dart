import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../data/catalog_repository.dart';

final orgListingsProvider = StreamProvider.family
    .autoDispose<List<Map<String, dynamic>>, String>(
      (ref, orgId) =>
          ref.watch(catalogRepositoryProvider).watchOrgListings(orgId),
    );

class BusinessListingsScreen extends ConsumerWidget {
  const BusinessListingsScreen({
    super.key,
    required this.orgId,
    required this.orgType,
  });

  final String orgId;
  final String orgType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listingsAsync = ref.watch(orgListingsProvider(orgId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Organization Listings'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Create Listing',
            onPressed: () =>
                context.push('/org/$orgId/create-listing?type=$orgType'),
          ),
        ],
      ),
      body: listingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: FilledButton(
                onPressed: () =>
                    context.push('/org/$orgId/create-listing?type=$orgType'),
                child: const Text('Create First Listing'),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(KsSpacing.gutter),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final l = items[index];
              final status = l['status'] as String? ?? '';
              final version = (l['version'] as num?)?.toInt() ?? 1;
              final id = l['id'] as String;
              final salePaisa = (l['priceSalePaisa'] as num?)?.toInt() ?? 0;
              final avail = (l['availableQty'] as num?)?.toInt() ?? 0;
              return Card(
                child: ListTile(
                  title: Text('${l['title']}'),
                  subtitle: Text(
                    '${l['type']} · $status · $avail left · ${formatPaisaAsRs(salePaisa)}',
                  ),
                  trailing: status == 'ACTIVE'
                      ? TextButton(
                          onPressed: () => ref
                              .read(catalogRepositoryProvider)
                              .pauseListing(id, version),
                          child: const Text('Pause'),
                        )
                      : status == 'PAUSED'
                      ? TextButton(
                          onPressed: () => ref
                              .read(catalogRepositoryProvider)
                              .resumeListing(id, version),
                          child: const Text('Resume'),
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
