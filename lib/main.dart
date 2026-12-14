import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/constants/app_constants.dart';
import 'core/database/database_helper.dart';
import 'features/assistant/nebras_bot_widget.dart';
import 'features/dashboard/home_dashboard_screen.dart';
import 'role_manager.dart';
import 'supabase_sync.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  await RoleManager.init();
  await DatabaseHelper.instance.database;

  // محاولة مزامنة سحابية صامتة عند بدء التشغيل
  unawaited(SupabaseSyncService.syncNow());

  runApp(const NebrasPosApp());
}

class NebrasPosApp extends StatelessWidget {
  const NebrasPosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      navigatorKey: appNavigatorKey,
      locale: const Locale('ar', 'YE'),
      supportedLocales: const [
        Locale('ar', 'YE'),
        Locale('ar'),
        Locale('en'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppConstants.primaryBlue,
          primary: AppConstants.primaryBlue,
          secondary: AppConstants.accentTeal,
        ),
        scaffoldBackgroundColor: AppConstants.surfaceBg,
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          elevation: 0,
        ),
      ),
      builder: (context, child) {
        return Stack(
          children: [
            if (child != null) child,
            FloatingDraggableBotButton(navigatorKey: appNavigatorKey),
          ],
        );
      },
      home: const HomeDashboardScreen(),
    );
  }
}
