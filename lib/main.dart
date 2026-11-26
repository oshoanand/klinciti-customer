import 'dart:developer';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

// Core Imports
import 'core/notifications/notification_service.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/date_formatter.dart';
import 'shared/widgets/global_network_wrapper.dart';

// Feature Imports
import 'features/auth/providers/auth_provider.dart';
import 'firebase_options.dart';

Future<void> main() async {
  // 1. Ensure Flutter bindings are initialized before calling native plugins
  WidgetsFlutterBinding.ensureInitialized();

  // 2. Silence debugPrint in release builds so tokens/PII never reach logcat
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  // 3. Global error hooks (prevents silent release failures; ready for Crashlytics/Sentry)
  FlutterError.onError = (FlutterErrorDetails details) {
    if (kDebugMode) {
      FlutterError.presentError(details);
    }
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    if (kDebugMode) {
      log('Unhandled async error', error: error, stackTrace: stack);
    }
    return true;
  };

  // 4. Lock orientation to portrait for consistent mobile UX
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // 5. Initialize Firebase & Background FCM Handler safely
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  } catch (e) {
    if (kDebugMode) log('⚠️ Firebase initialization error: $e');
  }

  // 6. Initialize Russian Locale Date Formatting safely
  try {
    await initializeDateFormatting('ru_RU', null);
    await DateFormatter.initialize();
  } catch (e) {
    if (kDebugMode) log('⚠️ DateFormatter initialization error: $e');
  }

  // 7. Create top-level Riverpod ProviderContainer
  final container = ProviderContainer();

  // 8. Pre-load Auth State safely (never block runApp on storage/network errors)
  try {
    await container.read(authControllerProvider).checkInitialAuth();
  } catch (e) {
    if (kDebugMode) log('⚠️ Initial auth check error: $e');
  }

  // 9. Initialize Push Notifications & Local Notification Channels safely
  try {
    final notificationService = container.read(notificationServiceProvider);
    await notificationService.initialize();
  } catch (e) {
    if (kDebugMode) log('⚠️ NotificationService initialization error: $e');
  }

  // 10. Run the App
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const KlincitiCustomerApp(),
    ),
  );
}

class KlincitiCustomerApp extends ConsumerWidget {
  const KlincitiCustomerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'Klinciti',
      debugShowCheckedModeBanner: false,

      // Wraps the entire app to show "No Internet" banners globally
      builder: (context, child) {
        return GlobalNetworkWrapper(child: child ?? const SizedBox.shrink());
      },

      // ==========================================
      // THEMING (Forced Light Mode to match Slate/White UI cards)
      // ==========================================
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.light,

      // ==========================================
      // LOCALIZATION (ru_RU)
      // ==========================================
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('ru', 'RU'), Locale('en', 'US')],
      locale: const Locale('ru', 'RU'),

      // ==========================================
      // ROUTING
      // ==========================================
      routerConfig: router,
    );
  }
}
