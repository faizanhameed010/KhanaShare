import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../data/catalog_repository.dart';

class CreateListingScreen extends ConsumerStatefulWidget {
  const CreateListingScreen({
    super.key,
    required this.orgId,
    required this.orgType,
  });

  final String orgId;
  final String orgType;

  @override
  ConsumerState<CreateListingScreen> createState() =>
      _CreateListingScreenState();
}

class _CreateListingScreenState extends ConsumerState<CreateListingScreen> {
  late String _listingType;
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '5');
  final _unitCtrl = TextEditingController(text: 'box');
  final _origRsCtrl = TextEditingController(text: '500');
  final _saleRsCtrl = TextEditingController(text: '200');
  final _batchCtrl = TextEditingController(text: 'BATCH-01');
  final _weightCtrl = TextEditingController(text: '1000');
  final _storageDeclCtrl = TextEditingController(
    text: 'Stored in clean food-safe display',
  );
  final _markedDateCtrl = TextEditingController(
    text: DateTime.now()
        .add(const Duration(days: 2))
        .toIso8601String()
        .split('T')
        .first,
  );
  String _storageType = 'AMBIENT';
  String _markedDateType = 'USE_BY';
  String _produceCondition = 'RIPE_USE_SOON';
  bool _packagingIntact = true;
  bool _safeDeclaration = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.orgType == 'GROCERY') {
      _listingType = 'PACKAGED';
    } else if (widget.orgType == 'PRODUCE_MERCHANT') {
      _listingType = 'PRODUCE';
    } else {
      _listingType = 'PREPARED';
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _qtyCtrl.dispose();
    _unitCtrl.dispose();
    _origRsCtrl.dispose();
    _saleRsCtrl.dispose();
    _batchCtrl.dispose();
    _weightCtrl.dispose();
    _storageDeclCtrl.dispose();
    _markedDateCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final origRs = int.tryParse(_origRsCtrl.text.trim()) ?? 0;
    final saleRs = int.tryParse(_saleRsCtrl.text.trim()) ?? 0;
    if (qty <= 0 || origRs <= saleRs || saleRs <= 0) {
      setState(
        () => _error = 'Check quantity and ensure sale price < original price.',
      );
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final now = DateTime.now().toUtc();
    final start = now.add(const Duration(minutes: 30)).toIso8601String();
    final end = now.add(const Duration(hours: 4)).toIso8601String();

    final safety = <String, dynamic>{
      'storageType': _storageType,
      'storageDeclaration': _storageDeclCtrl.text.trim(),
      'allergenStatus': 'UNKNOWN',
      'allergenList': <String>[],
      'packagingIntact': _packagingIntact,
      'edibleSafeDeclaration': _safeDeclaration,
      if (_listingType == 'PREPARED') 'preparedAt': now.toIso8601String(),
      if (_listingType == 'PACKAGED') ...{
        'markedDateType': _markedDateType,
        'markedDateRaw': _markedDateCtrl.text.trim(),
      },
      if (_listingType == 'PRODUCE') ...{
        'produceCondition': _produceCondition,
        'conditionAssessmentAt': now.toIso8601String(),
      },
    };

    try {
      await ref
          .read(catalogRepositoryProvider)
          .createAndPublishListing(
            orgId: widget.orgId,
            type: _listingType,
            listingFields: {
              'title': _titleCtrl.text.trim(),
              'description': _descCtrl.text.trim(),
              'quantityTotal': qty,
              'unitLabel': _unitCtrl.text.trim(),
              if (_listingType == 'PRODUCE')
                'packWeightGrams':
                    int.tryParse(_weightCtrl.text.trim()) ?? 1000,
              'priceOriginalPaisa': origRs * 100,
              'priceSalePaisa': saleRs * 100,
              if (_listingType != 'PREPARED') 'batchId': _batchCtrl.text.trim(),
              'pickupStartAt': start,
              'pickupEndAt': end,
              'safeHandoverAt': end,
              'safety': safety,
            },
          );
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Failed to publish listing: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create Surplus Listing')),
      body: ListView(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        children: [
          if (widget.orgType == 'GROCERY')
            DropdownButtonFormField<String>(
              initialValue: _listingType,
              decoration: const InputDecoration(labelText: 'Listing Wizard'),
              items: const [
                DropdownMenuItem(
                  value: 'PACKAGED',
                  child: Text('Packaged Groceries'),
                ),
                DropdownMenuItem(
                  value: 'PRODUCE',
                  child: Text('Fresh Produce'),
                ),
              ],
              onChanged: (v) =>
                  setState(() => _listingType = v ?? _listingType),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _unitCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Unit (box/pack/meal)',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _origRsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Original Price (Rs.)',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _saleRsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Sale Price (Rs.)',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _storageType,
            decoration: const InputDecoration(labelText: 'Storage Method'),
            items: const [
              DropdownMenuItem(value: 'AMBIENT', child: Text('Ambient')),
              DropdownMenuItem(
                value: 'AMBIENT_HOT',
                child: Text('Hot Insulated'),
              ),
              DropdownMenuItem(
                value: 'CHILLED',
                child: Text('Chilled (Fridge)'),
              ),
              DropdownMenuItem(value: 'FROZEN', child: Text('Frozen')),
            ],
            onChanged: (v) => setState(() => _storageType = v ?? _storageType),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _storageDeclCtrl,
            decoration: const InputDecoration(labelText: 'Storage Declaration'),
          ),
          if (_listingType != 'PREPARED') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _batchCtrl,
              decoration: const InputDecoration(labelText: 'Batch / Lot ID'),
            ),
          ],
          if (_listingType == 'PACKAGED') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _markedDateType,
              decoration: const InputDecoration(labelText: 'Marked Date Type'),
              items: const [
                DropdownMenuItem(value: 'USE_BY', child: Text('Use By')),
                DropdownMenuItem(value: 'EXPIRY', child: Text('Expiry')),
                DropdownMenuItem(
                  value: 'BEST_BEFORE',
                  child: Text('Best Before'),
                ),
              ],
              onChanged: (v) =>
                  setState(() => _markedDateType = v ?? _markedDateType),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _markedDateCtrl,
              decoration: const InputDecoration(
                labelText: 'Printed Date (YYYY-MM-DD)',
              ),
            ),
          ],
          if (_listingType == 'PRODUCE') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _produceCondition,
              decoration: const InputDecoration(labelText: 'Produce Condition'),
              items: const [
                DropdownMenuItem(
                  value: 'RIPE_USE_SOON',
                  child: Text('Ripe — Use Soon'),
                ),
                DropdownMenuItem(
                  value: 'EXCESS_STOCK',
                  child: Text('Excess Stock'),
                ),
                DropdownMenuItem(
                  value: 'COSMETIC_IMPERFECTION',
                  child: Text('Cosmetic Imperfection'),
                ),
                DropdownMenuItem(
                  value: 'END_OF_DAY',
                  child: Text('End of Day'),
                ),
              ],
              onChanged: (v) =>
                  setState(() => _produceCondition = v ?? _produceCondition),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _weightCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Net Weight per Pack (grams)',
              ),
            ),
          ],
          CheckboxListTile(
            value: _packagingIntact,
            onChanged: (v) => setState(() => _packagingIntact = v ?? false),
            title: const Text('Packaging is intact and uncontaminated'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
          CheckboxListTile(
            value: _safeDeclaration,
            onChanged: (v) => setState(() => _safeDeclaration = v ?? false),
            title: const Text(
              'I declare this food is safe and fit for human consumption',
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: KsColors.danger)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: const Text('Create & Publish Listing'),
          ),
        ],
      ),
    );
  }
}
