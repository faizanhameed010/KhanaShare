import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/firebase_bootstrap.dart';
import 'app/router.dart';
import 'app/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await bootstrapFirebase();
  runApp(const ProviderScope(child: KhanaShareApp()));
}

class KhanaShareApp extends ConsumerWidget {
  const KhanaShareApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'KhanaShare',
      debugShowCheckedModeBanner: false,
      theme: buildKsTheme(),
      routerConfig: router,
    );
  }
}
