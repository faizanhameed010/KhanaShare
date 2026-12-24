import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../auth/application/session_provider.dart';
import '../application/cart_provider.dart';
import '../data/orders_repository.dart';
import 'payment_screen.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _checkoutAll() async {
    final session = ref.read(sessionProvider).value;
    if (session == null || !session.isAuthenticated) {
      context.push('/auth/phone');
      return;
    }

    final items = List<CartItem>.from(ref.read(cartProvider));
    if (items.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    final repo = ref.read(ordersRepositoryProvider);
    final cart = ref.read(cartProvider.notifier);
    int reservedCount = 0;
    final errors = <String>[];

    for (final item in items) {
      if (!mounted ||
          ref.read(sessionProvider).value?.profile?.uid !=
              session.profile?.uid) {
        break;
      }
      try {
        await repo.reserveOrder(
          requestId: item.requestId,
          listingId: item.listing.listingId,
          qty: item.qty,
          expectedVersion: item.listing.version,
          expectedPricePaisa: item.listing.priceSalePaisa,
        );
        cart.markReserved(item);
        reservedCount++;
      } on FirebaseFunctionsException catch (e) {
        final reason = e.details is Map ? (e.details as Map)['reason'] : null;
        if (reason == 'PRICE_CHANGED') {
          errors.add(
            '${item.listing.title}: price/stock updated — remove & re-add.',
          );
        } else {
          errors.add('${item.listing.title}: ${e.message ?? e.code}');
        }
      } catch (_) {
        errors.add(
          '${item.listing.title}: Check your orders and retry if needed.',
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = errors.isEmpty ? null : errors.join('\n');
    });

    if (reservedCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Reserved $reservedCount item(s). Pay cash at pickup!'),
        ),
      );
      if (errors.isEmpty) {
        await Navigator.of(context).maybePop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(cartProvider);
    final totalPaisa = items.fold<int>(0, (s, i) => s + i.lineTotalPaisa);

    // Group items by seller ID for clear pickup coordination
    final grouped = <String, List<CartItem>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.listing.orgId, () => []).add(item);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Your Cart'),
        actions: [
          if (items.isNotEmpty)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => ref.read(cartProvider.notifier).clear(),
              child: const Text('Clear'),
            ),
        ],
      ),
      body: items.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(KsSpacing.gutter),
                child: Text(
                  'Your cart is empty. Add surplus items from Explore.',
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(KsSpacing.gutter),
                    children: [
                      for (final entry in grouped.entries) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 6),
                          child: Text(
                            entry.value.first.listing.orgName,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        for (final item in entry.value)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Card(
                              child: ListTile(
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(
                                    width: 48,
                                    height: 48,
                                    child:
                                        item.listing.photoRefs.isNotEmpty &&
                                            item.listing.photoRefs.first
                                                .startsWith('assets/')
                                        ? Image.asset(
                                            item.listing.photoRefs.first,
                                            fit: BoxFit.cover,
                                          )
                                        : Container(
                                            color: KsColors.greenLight,
                                            child: const Icon(
                                              Icons.fastfood,
                                              color: KsColors.green,
                                            ),
                                          ),
                                  ),
                                ),
                                title: Text(item.listing.title),
                                subtitle: Text(
                                  '${formatPaisaAsRs(item.listing.priceSalePaisa)} × ${item.qty} = ${formatPaisaAsRs(item.lineTotalPaisa)}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                      onPressed: _busy
                                          ? null
                                          : () => ref
                                                .read(cartProvider.notifier)
                                                .setQty(
                                                  item.listing.listingId,
                                                  item.qty - 1,
                                                ),
                                    ),
                                    Text('${item.qty}'),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                      ),
                                      onPressed: _busy
                                          ? null
                                          : () => ref
                                                .read(cartProvider.notifier)
                                                .setQty(
                                                  item.listing.listingId,
                                                  item.qty + 1,
                                                ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: const TextStyle(color: KsColors.danger),
                        ),
                      ],
                    ],
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(KsSpacing.gutter),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Cash Due at Pickup:',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const Spacer(),
                            Text(
                              formatPaisaAsRs(totalPaisa),
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(color: KsColors.green),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const PaymentScreen(),
                                  ),
                                ),
                          icon: const Icon(Icons.payment_rounded),
                          label: const Text('Proceed to Payment'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: _busy ? null : _checkoutAll,
                          child: _busy
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Reserve All (Cash on Pickup)'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
