import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../app/firebase_bootstrap.dart';

Future<void> showCollectionSettings(BuildContext context, String orgId) async {
  try {
    final data =
        (await appFirestore.collection('charityProfiles').doc(orgId).get())
            .data();
    if (!context.mounted || data == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _CollectionSettings(orgId: orgId, profile: data),
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load collection settings.')),
      );
    }
  }
}

class _CollectionSettings extends StatefulWidget {
  const _CollectionSettings({required this.orgId, required this.profile});
  final String orgId;
  final Map<String, dynamic> profile;

  @override
  State<_CollectionSettings> createState() => _CollectionSettingsState();
}

class _CollectionSettingsState extends State<_CollectionSettings> {
  late bool enabled = widget.profile['enabled'] == true;
  late bool chilled = widget.profile['handlesChilled'] == true;
  late int daily = widget.profile['capacityPerDay'] ?? 50;
  late int pickup = widget.profile['maxPerPickup'] ?? 50;
  late final foods = Set<String>.from(widget.profile['foodCapabilities'] ?? []);
  String? error;
  bool busy = false;

  Future<void> save() async {
    if (daily < 1 ||
        daily > 5000 ||
        pickup < 1 ||
        pickup > 1000 ||
        pickup > daily ||
        foods.isEmpty) {
      setState(
        () => error = 'Choose a food type and valid limits. A pickup cannot exceed daily capacity.',
      );
      return;
    }
    setState(() => busy = true);
    try {
      await appFunctions.httpsCallable('updateCharityProfile').call({
        'requestId': const Uuid().v4(),
        'orgId': widget.orgId,
        'fields': {
          'enabled': enabled,
          'capacityPerDay': daily,
          'maxPerPickup': pickup,
          'handlesChilled': chilled,
          'foodCapabilities': foods.toList(),
        },
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not save. Check your permissions and existing commitments.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Collection settings'),
    content: SingleChildScrollView(
      child: AbsorbPointer(
        absorbing: busy,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Receive new offers'),
              value: enabled,
              onChanged: (v) => setState(() => enabled = v),
            ),
            TextFormField(
              initialValue: '$daily',
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Portions per day (1–5000)',
              ),
              onChanged: (v) => daily = int.tryParse(v) ?? 0,
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: '$pickup',
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Per pickup (1–1000)',
              ),
              onChanged: (v) => pickup = int.tryParse(v) ?? 0,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cold storage available'),
              value: chilled,
              onChanged: (v) => setState(() => chilled = v),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final food in ['PREPARED', 'PACKAGED', 'PRODUCE'])
                  FilterChip(
                    label: Text(food.toLowerCase()),
                    selected: foods.contains(food),
                    onSelected: (v) => setState(() {
                      if (v) {
                        foods.add(food);
                      } else {
                        foods.remove(food);
                      }
                    }),
                  ),
              ],
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? 'Saving…' : 'Save'),
      ),
    ],
  );
}
