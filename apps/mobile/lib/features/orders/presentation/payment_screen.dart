import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../auth/application/session_provider.dart';
import '../application/cart_provider.dart';
import '../data/orders_repository.dart';

enum CheckoutPaymentMethod {
  cash(
    'Cash on Pickup',
    'Pay at store counter when collecting',
    Icons.payments_outlined,
  ),
  jazzcash(
    'JazzCash',
    'Mobile wallet (demo preview)',
    Icons.phone_iphone_rounded,
  ),
  easypaisa(
    'Easypaisa',
    'Mobile wallet (demo preview)',
    Icons.account_balance_wallet_outlined,
  ),
  card(
    'Debit / Credit Card',
    'Visa / Mastercard (demo preview)',
    Icons.credit_card_rounded,
  );

  const CheckoutPaymentMethod(this.title, this.subtitle, this.icon);
  final String title;
  final String subtitle;
  final IconData icon;
}

class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key});

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  CheckoutPaymentMethod _method = CheckoutPaymentMethod.cash;
  final _walletCtrl = TextEditingController(text: '03001110001');
  bool _busy = false;
  bool _confirmed = false;
  int _reservedCount = 0;
  String? _error;

  @override
  void dispose() {
    _walletCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmAndPay() async {
    final session = ref.read(sessionProvider).value;
    if (session == null || !session.isAuthenticated) {
      context.push('/auth/phone');
      return;
    }

    final items = List<CartItem>.from(ref.read(cartProvider));
    if (items.isEmpty) return;

    if ((_method == CheckoutPaymentMethod.jazzcash ||
            _method == CheckoutPaymentMethod.easypaisa) &&
        _walletCtrl.text.trim().length < 10) {
      setState(() => _error = 'Enter a valid 11-digit mobile wallet number.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final repo = ref.read(ordersRepositoryProvider);
    final cart = ref.read(cartProvider.notifier);
    int reserved = 0;
    final errors = <String>[];

    for (final item in items) {
      try {
        await repo.reserveOrder(
          requestId: item.requestId,
          listingId: item.listing.listingId,
          qty: item.qty,
          expectedVersion: item.listing.version,
          expectedPricePaisa: item.listing.priceSalePaisa,
        );
        cart.markReserved(item);
        reserved++;
      } on FirebaseFunctionsException catch (e) {
        errors.add('${item.listing.title}: ${e.message ?? e.code}');
      } catch (e) {
        errors.add('${item.listing.title}: $e');
      }
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _reservedCount = reserved;
      _confirmed = reserved > 0 && errors.isEmpty;
      _error = errors.isEmpty ? null : errors.join('\n');
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(cartProvider);
    final totalPaisa = items.fold<int>(0, (s, i) => s + i.lineTotalPaisa);
    final originalPaisa = items.fold<int>(
      0,
      (s, i) => s + (i.listing.priceOriginalPaisa * i.qty),
    );
    final savedPaisa = originalPaisa > totalPaisa
        ? originalPaisa - totalPaisa
        : 0;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (_confirmed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Payment & Confirmation')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: const BoxDecoration(
                    color: KsColors.greenLight,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: KsColors.green,
                    size: 56,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Order Reserved!',
                  style: textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$_reservedCount item(s) reserved via ${_method.title}. Show your QR code in the Orders tab when picking up.',
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => context.go('/home'),
                    child: const Text('Back to Home'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Checkout & Payment')),
      body: items.isEmpty
          ? const Center(child: Text('Your cart is empty.'))
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(KsSpacing.gutter),
                    children: [
                      Text(
                        'Order Summary',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              for (final item in items)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${item.qty}x ${item.listing.title}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        formatPaisaAsRs(item.lineTotalPaisa),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (savedPaisa > 0) ...[
                                const Divider(),
                                Row(
                                  children: [
                                    Text(
                                      'Food Rescue Savings',
                                      style: TextStyle(color: scheme.primary),
                                    ),
                                    const Spacer(),
                                    Text(
                                      '-${formatPaisaAsRs(savedPaisa)}',
                                      style: TextStyle(
                                        color: scheme.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              const Divider(),
                              Row(
                                children: [
                                  Text(
                                    'Total Payable',
                                    style: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    formatPaisaAsRs(totalPaisa),
                                    style: textTheme.titleMedium?.copyWith(
                                      color: KsColors.green,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Select Payment Method',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final m in CheckoutPaymentMethod.values)
                        Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: _method == m
                                  ? KsColors.green
                                  : scheme.outlineVariant,
                              width: _method == m ? 2 : 1,
                            ),
                          ),
                          child: ListTile(
                            leading: Icon(
                              m.icon,
                              color: _method == m
                                  ? KsColors.green
                                  : scheme.onSurfaceVariant,
                            ),
                            title: Text(
                              m.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(m.subtitle),
                            trailing: Icon(
                              _method == m
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              color: _method == m
                                  ? KsColors.green
                                  : scheme.onSurfaceVariant,
                            ),
                            onTap: _busy
                                ? null
                                : () => setState(() => _method = m),
                          ),
                        ),
                      if (_method == CheckoutPaymentMethod.jazzcash ||
                          _method == CheckoutPaymentMethod.easypaisa) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _walletCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: '${_method.title} Mobile Number',
                            hintText: '03XXXXXXXXX',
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
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: _busy ? null : _confirmAndPay,
                        child: _busy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                'Confirm & Pay ${formatPaisaAsRs(totalPaisa)}',
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
