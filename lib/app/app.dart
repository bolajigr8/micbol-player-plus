import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_strings.dart';
import '../core/services/router.dart';
import '../core/services/screen_rotation.dart';
import '../providers/theme_provider.dart';
import '../theme/app_theme.dart';

/// Root widget: theme (follows the phone, or the user's choice) + router.
class MicbolApp extends ConsumerStatefulWidget {
  const MicbolApp({super.key});

  @override
  ConsumerState<MicbolApp> createState() => _MicbolAppState();
}

class _MicbolAppState extends ConsumerState<MicbolApp> {
  late final AppLifecycleListener _lifecycle;
  bool _rotationSet = false;

  @override
  void initState() {
    super.initState();
    // Back in the app after minimising it: Android may have missed or forgotten the last rotation request.
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(screenRotationProvider).apply());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_rotationSet) return;
    _rotationSet = true;
    ref.read(screenRotationProvider).pages(displaySize(context));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = ref.watch(themeSettingsProvider);
    return MaterialApp.router(
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: look.pureBlack ? AppTheme.pureBlack() : AppTheme.dark(),
      themeMode: look.mode,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
