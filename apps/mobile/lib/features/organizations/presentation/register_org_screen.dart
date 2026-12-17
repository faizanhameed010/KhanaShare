import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/validation/pk_phone.dart';
import '../data/application_repository.dart';

class RegisterOrgScreen extends ConsumerStatefulWidget {
  const RegisterOrgScreen({super.key});

  @override
  ConsumerState<RegisterOrgScreen> createState() => _RegisterOrgScreenState();
}

class _RegisterOrgScreenState extends ConsumerState<RegisterOrgScreen> {
  String _orgType = 'RESTAURANT';
  String _cityId = 'islamabad';
  String _areaId = 'f10';
  final _legalNameCtrl = TextEditingController();
  final _displayNameCtrl = TextEditingController();
  final _contactPersonCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController(text: '0300');
  final _addressCtrl = TextEditingController();
  final _hoursCtrl = TextEditingController(text: '09:00-22:00 PKT');
  final _descCtrl = TextEditingController();
  bool _agreed = false;
  bool _busy = false;
  String? _evidenceId;
  String? _error;

  static const _orgTypes = [
    ('RESTAURANT', 'Restaurant'),
    ('BAKERY', 'Bakery'),
    ('GROCERY', 'Grocery Store'),
    ('PRODUCE_MERCHANT', 'Produce Merchant'),
    ('WEDDING_HALL', 'Wedding Hall'),
    ('CHARITY', 'Welfare Organization / Charity'),
  ];

  @override
  void dispose() {
    _legalNameCtrl.dispose();
    _displayNameCtrl.dispose();
    _contactPersonCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _hoursCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadEvidence() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    await _uploadBytes(bytes, 'image/jpeg');
  }

  Future<void> _uploadDemoSample() async {
    // 1x1 valid minimal PNG header bytes for emulator demo testing without camera/gallery
    final pngBytes = Uint8List.fromList([
      137,
      80,
      78,
      71,
      13,
      10,
      26,
      10,
      0,
      0,
      0,
      13,
      73,
      72,
      68,
      82,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      1,
      8,
      6,
      0,
      0,
      0,
      31,
      21,
      196,
      137,
      0,
      0,
      0,
      10,
      73,
      68,
      65,
      84,
      120,
      156,
      99,
      0,
      1,
      0,
      0,
      5,
      0,
      1,
      13,
      10,
      45,
      180,
      0,
      0,
      0,
      0,
      73,
      69,
      78,
      68,
      174,
      66,
      96,
      130,
    ]);
    await _uploadBytes(pngBytes, 'image/png');
  }

  Future<void> _uploadBytes(Uint8List bytes, String mimeType) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ref
          .read(applicationRepositoryProvider)
          .uploadEvidence(
            kind: _orgType == 'CHARITY' ? 'ORG_CHARITY_REG' : 'ORG_LICENSE',
            mimeType: mimeType,
            bytes: bytes,
          );
      if (mounted) {
        setState(() {
          _evidenceId = id;
          _busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Upload failed: $e';
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_evidenceId == null) {
      setState(
        () =>
            _error = 'Please upload supporting registration/license evidence.',
      );
      return;
    }
    if (!isValidPkMobile(_phoneCtrl.text)) {
      setState(() => _error = 'Enter a valid Pakistani mobile number.');
      return;
    }
    if (!_agreed) {
      setState(
        () => _error =
            'You must agree to KhanaShare food-safety & platform rules.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(applicationRepositoryProvider)
          .submitApplication(
            requestedOrgType: _orgType,
            submittedFields: {
              'legalName': _legalNameCtrl.text.trim(),
              'displayName': _displayNameCtrl.text.trim(),
              'contactPerson': _contactPersonCtrl.text.trim(),
              'businessPhone': _phoneCtrl.text.trim(),
              'cityId': _cityId,
              'areaId': _areaId,
              'address': _addressCtrl.text.trim(),
              'publicConsentAddress': true,
              'openingHours': _hoursCtrl.text.trim(),
              'description': _descCtrl.text.trim(),
              'agreedToRules': true,
            },
            evidenceIds: [_evidenceId!],
          );
      if (mounted) {
        context.go('/account/applications');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Submission failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register Business / Charity')),
      body: ListView(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        children: [
          DropdownButtonFormField<String>(
            initialValue: _orgType,
            decoration: const InputDecoration(labelText: 'Organization Type'),
            items: _orgTypes
                .map((e) => DropdownMenuItem(value: e.$1, child: Text(e.$2)))
                .toList(),
            onChanged: (v) => setState(() => _orgType = v ?? _orgType),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _legalNameCtrl,
            decoration: const InputDecoration(labelText: 'Legal Name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _displayNameCtrl,
            decoration: const InputDecoration(labelText: 'Public Display Name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contactPersonCtrl,
            decoration: const InputDecoration(labelText: 'Contact Person'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Business Phone (03XXXXXXXXX)',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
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
                      _areaId = v == 'islamabad' ? 'f10' : 'saddar';
                    });
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _areaId,
                  decoration: const InputDecoration(labelText: 'Area'),
                  items:
                      (_cityId == 'islamabad'
                              ? const [
                                  ('f10', 'F-10'),
                                  ('f11', 'F-11'),
                                  ('g9', 'G-9'),
                                  ('g13', 'G-13'),
                                ]
                              : const [
                                  ('saddar', 'Saddar'),
                                  ('satellite_town', 'Satellite Town'),
                                ])
                          .map(
                            (a) => DropdownMenuItem(
                              value: a.$1,
                              child: Text(a.$2),
                            ),
                          )
                          .toList(),
                  onChanged: (v) => setState(() => _areaId = v ?? _areaId),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _addressCtrl,
            decoration: const InputDecoration(labelText: 'Street Address'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _hoursCtrl,
            decoration: const InputDecoration(
              labelText: 'Opening / Pickup Hours',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _pickAndUploadEvidence,
                  icon: const Icon(Icons.upload_file),
                  label: Text(
                    _evidenceId == null
                        ? 'Upload Evidence'
                        : 'Evidence Uploaded',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _busy ? null : _uploadDemoSample,
                child: const Text('Use Demo Sample'),
              ),
            ],
          ),
          CheckboxListTile(
            value: _agreed,
            onChanged: _busy
                ? null
                : (v) => setState(() => _agreed = v ?? false),
            title: const Text(
              'I confirm all details are accurate and agree to KhanaShare rules.',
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
            child: const Text('Submit Application'),
          ),
        ],
      ),
    );
  }
}
