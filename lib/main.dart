import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/constants/app_constants.dart';
import 'core/database/database_helper.dart';
import 'core/database/sector_and_activation_db.dart';
import 'core/sync/deep_link_handler.dart';
import 'core/sync/distributor_activation_service.dart';
import 'features/assistant/nebras_bot_widget.dart';
import 'features/auth/unified_activation_screen.dart';
import 'features/dashboard/home_dashboard_screen.dart';
import 'role_manager.dart';
import 'supabase_sync.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  // تسجيل بروتوكول nebrassoft:// في الويندوز والتقاط الرابط إن وُجد
  await DeepLinkHandler.registerWindowsProtocolIfNeeded();
  DeepLinkHandler.captureFromStartup(
    cliArgs: args,
    initialRoute: WidgetsBinding.instance.platformDispatcher.defaultRouteName,
  );

  await RoleManager.init();
  await DatabaseHelper.instance.database;
  await SectorAndActivationDb.ensureTablesInitialized();

  unawaited(SupabaseSyncService.syncNow());
  unawaited(DistributorActivationService.processPendingSyncQueue());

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
      home: const ActivationGate(
        child: HomeDashboardScreen(),
      ),
    );
  }
}

class ActivationGate extends StatefulWidget {
  final Widget child;

  const ActivationGate({
    super.key,
    required this.child,
  });

  @override
  State<ActivationGate> createState() => _ActivationGateState();
}

class _ActivationGateState extends State<ActivationGate>
    with WidgetsBindingObserver {
  bool _isChecking = true;
  bool _isActivated = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkActivationStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isActivated) {
      unawaited(DistributorActivationService.processPendingSyncQueue());
    }
  }

  /// استقبال رابط التفعيل المباشر في الأندرويد إذا كان التطبيق مفتوحاً في الخلفية
  @override
  Future<bool> didPushRouteInformation(
      RouteInformation routeInformation) async {
    final location = routeInformation.uri.toString();
    if (DeepLinkHandler.handleIncomingUriString(location)) {
      return true;
    }
    return super.didPushRouteInformation(routeInformation);
  }

  Future<void> _checkActivationStatus() async {
    try {
      await SectorAndActivationDb.ensureTablesInitialized();

      final db = await DatabaseHelper.instance.database;
      final rows = await db.query(
        'settings',
        where: 'key = ?',
        whereArgs: ['is_activated'],
        limit: 1,
      );

      final activated =
          rows.isNotEmpty && rows.first['value']?.toString() == 'true';

      if (activated) {
        unawaited(DistributorActivationService.processPendingSyncQueue());
      }

      if (mounted) {
        setState(() {
          _isActivated = activated;
          _isChecking = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isActivated = false;
          _isChecking = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isChecking) {
      return Scaffold(
        backgroundColor: AppConstants.surfaceBg,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppConstants.primaryBlue),
              const SizedBox(height: 16),
              const Text(
                'جاري التحقق من ترخيص النظام...',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
    }

    if (!_isActivated) {
      return ValueListenableBuilder<String?>(
        valueListenable: DeepLinkHandler.agentCodeNotifier,
        builder: (context, deepLinkCode, _) {
          return UnifiedActivationScreen(
            initialDeepLinkAgentCode: deepLinkCode,
            onActivationSuccess: () {
              if (mounted) {
                setState(() => _isActivated = true);
              }
            },
          );
        },
      );
    }

    return widget.child;
  }
}
