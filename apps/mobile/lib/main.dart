import 'package:cloud_functions/cloud_functions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/firebase_bootstrap.dart';
import 'app/theme.dart';
import 'core/config/app_env.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await bootstrapFirebase();
  runApp(const ProviderScope(child: KhanaShareApp()));
}

class KhanaShareApp extends StatelessWidget {
  const KhanaShareApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KhanaShare',
      debugShowCheckedModeBanner: false,
      theme: buildKsTheme(),
      home: const _Phase0Home(),
    );
  }
}

/// Phase 0 smoke screen: proves the app reaches the Functions emulator.
/// Replaced by the real router/auth flow in Phase 1.
class _Phase0Home extends StatefulWidget {
  const _Phase0Home();

  @override
  State<_Phase0Home> createState() => _Phase0HomeState();
}

class _Phase0HomeState extends State<_Phase0Home> {
  String _status = 'Not checked';
  bool _busy = false;

  Future<void> _ping() async {
    setState(() => _busy = true);
    try {
      final res = await FirebaseFunctions.instanceFor(region: functionsRegion)
          .httpsCallable('health')
          .call<Map<String, dynamic>>();
      setState(() => _status = 'Backend OK · ${res.data['serverTime']}');
    } on FirebaseFunctionsException catch (e) {
      setState(() => _status = 'Backend error: ${e.code}');
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('KhanaShare')),
      body: Padding(
        padding: const EdgeInsets.all(KsSpacing.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (AppEnv.isDemo)
              const Chip(
                label: Text('DEMO · fictional data · local emulators'),
              ),
            const SizedBox(height: 16),
            Text(
              'Phase 0 scaffold',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(_status),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _ping,
              child: const Text('Check backend'),
            ),
          ],
        ),
      ),
    );
  }
}
