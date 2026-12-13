import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../features/cloud/plate_cloud_screen.dart';
import '../features/experiments/presentation/experiments_home_screen.dart';
import 'local_home_native.dart'
    if (dart.library.js_interop) 'local_home_web.dart';
import '../shared/presentation/local_data_recovery_listener.dart';
import 'theme.dart';

class EasyCheckApp extends StatelessWidget {
  const EasyCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    final mobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    const provided = bool.hasEnvironment('SUPABASE_URL') ||
        bool.hasEnvironment('SUPABASE_PUBLISHABLE_KEY');
    // Never silently start writing new phone records locally in a build
    // with a missing or incomplete deployment configuration.
    final useAccount = provided ||
        (mobile && !const bool.fromEnvironment('PLATENOTE_LOCAL_ONLY'));
    return MaterialApp(
      title: 'PlateNote',
      debugShowCheckedModeBanner: false,
      theme: buildEasyCheckTheme(),
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child ?? const SizedBox.shrink(),
      ),
      home: useAccount
          ? PlateCloudScreen(
              previousRecords: mobile
                  ? const LocalDataRecoveryListener(
                      child: ExperimentsHomeScreen(legacyOnly: true))
                  : null)
          : const LocalDataRecoveryListener(child: localHome),
    );
  }
}
