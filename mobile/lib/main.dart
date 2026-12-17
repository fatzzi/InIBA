import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'core/router/app_router.dart';
import 'features/auth/presentation/auth_controller.dart';
import 'features/push/push_controller.dart';

void main() {
  runApp(const ProviderScope(child: InibaApp()));
}

class InibaApp extends ConsumerWidget {
  const InibaApp({super.key});

  @override
  Widget build(BuildContext context,WidgetRef ref) {
    // SCRUM-82: once logged in, register this phone for IBA Moment pushes (and open a tapped one).
    ref.listen(authProvider, (_, _) => ref.read(pushControllerProvider).onAuthChanged());
    return MaterialApp.router(
      scaffoldMessengerKey: scaffoldMessengerKey,
      title: 'InIBA',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
