import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../../shared/widgets/status_pill.dart';
import '../data/orders_repository.dart';
import '../domain/order_model.dart';

class OrderDetailScreen extends ConsumerStatefulWidget {
  const OrderDetailScreen({super.key, required this.order});

  final OrderModel order;

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen> {
  PickupTokenBundle? _bundle;
  bool _busy = false;
  String? _error;

  Future<void> _requestQr() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(ordersRepositoryProvider)
          .issuePickupToken(widget.order.id);
      if (mounted) {
        setState(() {
          _bundle = res;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not generate pickup code: $e';
        });
      }
    }
  }

  Future<void> _cancelOrder() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Reservation?'),
        content: const Text(
          'Are you sure you want to cancel this reservation?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Order'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(ordersRepositoryProvider)
          .cancelOrder(
            widget.order.id,
            'Canceled by buyer',
            widget.order.version,
          );
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Cancel failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final fmt = DateFormat('EEE dd MMM, HH:mm');
    final canCancel = o.isActive && DateTime.now().isBefore(o.cancelCutoffAt);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Order #${o.id.substring(0, o.id.length > 8 ? 8 : o.id.length)}',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          o.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      StatusPill.forStatus(o.status),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('${o.orgName} · ${o.qty} ${o.unitLabel}'),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: KsColors.greenLight,
                      borderRadius: BorderRadius.circular(KsSpacing.radiusSm),
                    ),
                    child: Text(
                      o.paymentStatus == 'CASH_RECORDED'
                          ? 'Cash Recorded: ${formatPaisaAsRs(o.totalPaisa)}'
                          : 'Cash Due at Pickup: ${formatPaisaAsRs(o.totalPaisa)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: KsColors.greenDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Pickup: ${fmt.format(o.pickupStartAt.toLocal())} – ${fmt.format(o.pickupEndAt.toLocal())}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (o.isActive) ...[
            if (_bundle != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(
                          'Pickup Pass',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        QrImageView(
                          data: '${o.id}|${_bundle!.token}',
                          version: QrVersions.auto,
                          size: 200,
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: KsColors.ivory,
                            borderRadius: BorderRadius.circular(
                              KsSpacing.radiusSm,
                            ),
                            border: Border.all(color: KsColors.border),
                          ),
                          child: Text(
                            'Fallback Code: ${_bundle!.fallbackCode}',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Expires at ${fmt.format(_bundle!.expiresAt.toLocal())}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            FilledButton.icon(
              onPressed: _busy ? null : _requestQr,
              icon: const Icon(Icons.qr_code),
              label: Text(
                _bundle == null ? 'Show Pickup QR & Code' : 'Refresh Pickup QR',
              ),
            ),
            if (canCancel) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _busy ? null : _cancelOrder,
                child: const Text('Cancel Reservation'),
              ),
            ],
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: KsColors.danger)),
          ],
        ],
      ),
    );
  }
}
