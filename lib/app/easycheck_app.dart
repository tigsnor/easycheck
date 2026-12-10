import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../features/cloud/plate_cloud_screen.dart';
import 'local_home_native.dart'
    if (dart.library.js_interop) 'local_home_web.dart';
import '../shared/presentation/local_data_recovery_listener.dart';
import 'theme.dart';

class EasyCheckApp extends StatelessWidget {
  const EasyCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PlateNote',
      debugShowCheckedModeBanner: false,
      theme: buildEasyCheckTheme(),
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child ?? const SizedBox.shrink(),
      ),
      home: kIsWeb &&
              (const bool.hasEnvironment('SUPABASE_URL') ||
                  const bool.hasEnvironment('SUPABASE_PUBLISHABLE_KEY'))
          ? const PlateCloudScreen()
          : const LocalDataRecoveryListener(child: localHome),
    );
  }
}
