import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../application/session_provider.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _nameCtrl = TextEditingController();
  String _cityId = 'islamabad';
  String _areaId = 'f10';
  String _locale = 'en';
  bool _busy = false;
  String? _error;

  static const _areasByCity = {
    'islamabad': [
      ('f10', 'F-10 Markaz'),
      ('f11', 'F-11 Markaz'),
      ('g9', 'G-9 Markaz'),
      ('g13', 'G-13'),
    ],
    'rawalpindi': [('saddar', 'Saddar'), ('satellite_town', 'Satellite Town')],
  };

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      setState(
        () =>
            _error = 'Please enter your display name (at least 2 characters).',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .updateProfile(
            displayName: name,
            cityId: _cityId,
            areaId: _areaId,
            locale: _locale,
          );
      await ref.read(sessionProvider.notifier).refreshSession();
      if (mounted) context.go('/home');
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save profile: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final areas = _areasByCity[_cityId]!;
    return Scaffold(
      appBar: AppBar(title: const Text('Complete Your Profile')),
      body: Padding(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Display Name'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _cityId,
              decoration: const InputDecoration(labelText: 'City'),
              items: const [
                DropdownMenuItem(value: 'islamabad', child: Text('Islamabad')),
                DropdownMenuItem(
                  value: 'rawalpindi',
                  child: Text('Rawalpindi'),
                ),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _cityId = v;
                  _areaId = _areasByCity[v]!.first.$1;
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _areaId,
              decoration: const InputDecoration(labelText: 'Area'),
              items: areas
                  .map((a) => DropdownMenuItem(value: a.$1, child: Text(a.$2)))
                  .toList(),
              onChanged: (v) => setState(() => _areaId = v ?? _areaId),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _locale,
              decoration: const InputDecoration(
                labelText: 'Preferred Language',
              ),
              items: const [
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'ur', child: Text('اردو (Urdu)')),
              ],
              onChanged: (v) => setState(() => _locale = v ?? 'en'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: KsColors.danger)),
            ],
            const Spacer(),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Save & Continue'),
            ),
          ],
        ),
      ),
    );
  }
}
