import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/config/service_areas.dart';
import '../../profile/presentation/profile_avatar.dart';
import '../application/session_provider.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.editing = false});
  final bool editing;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  ProfileAvatar _avatar = ProfileAvatar.panda;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(sessionProvider).value?.profile;
    if (profile == null) return;
    if (profile.profileCompleted) _nameCtrl.text = profile.displayName;
    _addressCtrl.text = profile.address;
    _avatar = ProfileAvatar.fromId(profile.avatarId);
    _locale = profile.locale;
    final areas = serviceAreas[profile.cityId];
    if (areas != null) {
      _cityId = profile.cityId;
      _areaId = areas.any((a) => a.$1 == profile.areaId)
          ? profile.areaId
          : areas.first.$1;
    }
  }

  String _cityId = 'islamabad';
  String _areaId = 'f10';
  String _locale = 'en';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _addressCtrl.dispose();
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
            avatarId: _avatar.name,
            address: _addressCtrl.text.trim(),
            displayName: name,
            cityId: _cityId,
            areaId: _areaId,
            locale: _locale,
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      await ref
          .read(sessionProvider.notifier)
          .refreshSession()
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() => _busy = false);
      if (ref.read(sessionProvider).hasError) {
        setState(
          () =>
              _error = 'Saved. Check your connection and reload your account.',
        );
        return;
      }
      if (widget.editing && context.canPop()) {
        context.pop();
      } else {
        context.go('/home');
      }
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
    final areas = serviceAreas[_cityId]!;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editing ? 'Edit profile' : 'Complete Your Profile'),
        actions: [
          if (!widget.editing)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => ref.read(sessionProvider.notifier).signOut(),
              child: const Text('Sign out'),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        child: AbsorbPointer(
          absorbing: _busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Choose your picture',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              AvatarPicker(
                value: _avatar,
                onChanged: (avatar) => setState(() => _avatar = avatar),
              ),
              const SizedBox(height: 24),
              TextField(
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Display Name'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _cityId,
                decoration: const InputDecoration(labelText: 'City'),
                items: const [
                  DropdownMenuItem(
                    value: 'islamabad',
                    child: Text('Islamabad'),
                  ),
                  DropdownMenuItem(
                    value: 'rawalpindi',
                    child: Text('Rawalpindi'),
                  ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _cityId = v;
                    _areaId = serviceAreas[v]!.first.$1;
                  });
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(_cityId),
                initialValue: _areaId,
                decoration: const InputDecoration(labelText: 'Area'),
                items: areas
                    .map(
                      (a) => DropdownMenuItem(value: a.$1, child: Text(a.$2)),
                    )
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
              const SizedBox(height: 16),
              TextField(
                controller: _addressCtrl,
                maxLength: 200,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Private address (optional)',
                  helperText: 'Kept off public listings.',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: KsColors.danger)),
              ],
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: Text(
                  _busy
                      ? 'Saving…'
                      : widget.editing
                      ? 'Save changes'
                      : 'Save & Continue',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccountStatusScreen extends ConsumerWidget {
  const AccountStatusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending =
        ref.watch(sessionProvider).value?.profile?.status == 'DELETION_PENDING';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 42),
                const SizedBox(height: 16),
                Text(
                  pending
                      ? 'Your account deletion request is pending.'
                      : 'Your account is currently unavailable.',
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: () => ref.read(sessionProvider.notifier).signOut(),
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
