import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/chat/providers/active_chat_provider.dart';
import '../../features/jobs/providers/job_provider.dart';
import '../../features/payments/providers/payment_preferences_provider.dart';
import '../../features/payments/providers/payment_provider.dart';
import '../../features/reviews/providers/review_provider.dart';
import '../network/api_client.dart';
import '../router/app_router.dart';
import '../router/route_names.dart';
import '../socket/socket_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  log('Background Customer FCM received: ${message.messageId}');
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService(
    ref.watch(apiClientProvider),
    rootNavigatorKey,
    ref.watch(socketServiceProvider),
    ref,
  );
  ref.onDispose(service.dispose);
  return service;
});

class NotificationService with WidgetsBindingObserver {
  static const String _appContext = kAppContext; // 'CUSTOMER'
  static const String _urgentChannelId = 'klinciti_high_priority';
  static const String _generalChannelId = 'klinciti_general';
  static const Duration _dedupeWindow = Duration(seconds: 60);

  static const Set<String> _shellBranchPaths = {
    '/',
    '/home',
    AppRoutes.jobs,
    AppRoutes.chatList,
  };

  static const Set<String> _jobAndReviewSubTypes = {
    'CUSTOMER_CASH_CONFIRM_REQUIRED',
    'CASH_CONFIRMED',
    'ADMIN_CASH_DISPUTE',
    'REVIEW_PROMPT',
    'REVIEW_REPLY_RECEIVED',
    'REVIEW_ADMIN_REPLY_RECEIVED',
    'REVIEW_APPEAL_RESOLVED',
  };

  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localPlugin =
      FlutterLocalNotificationsPlugin();

  final ApiClient _apiClient;
  final GlobalKey<NavigatorState> _navigatorKey;
  final SocketService _socketService;
  final Ref _ref;

  final Map<String, DateTime> _recentNotificationIds = {};

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onMessageOpenedSub;

  bool _isInitialized = false;
  bool _isLocalPluginReady = false;
  bool _isDisposed = false;
  bool _isAppInForeground = true;
  String? _lastRegisteredToken;
  String? _lastRegisteredUserId;

  NotificationService(
    this._apiClient,
    this._navigatorKey,
    this._socketService,
    this._ref,
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppInForeground = state == AppLifecycleState.resumed;
  }

  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _socketService.stopListening('notification', _handleSocketMessage);
    _tokenRefreshSub?.cancel();
    _onMessageSub?.cancel();
    _onMessageOpenedSub?.cancel();
  }

  Future<void> initialize() async {
    if (_isInitialized || _isDisposed) return;
    _isInitialized = true;

    WidgetsBinding.instance.addObserver(this);
    final currentLifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppInForeground =
        currentLifecycle == null ||
        currentLifecycle == AppLifecycleState.resumed;

    // 1. Register both urgent & general Android channels first
    await _initLocalNotifications();

    // 2. Listen to Socket.io notifications regardless of OS push permission
    _socketService.listen('notification', _handleSocketMessage);

    // 3. Background -> Foreground FCM tap
    _onMessageOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((msg) {
      if (_isDisposed) return;
      final data = Map<String, dynamic>.from(msg.data);
      if (!_matchesCustomerContext(data)) return;
      _refreshStateForEvent(data);
      _routeFromData(data);
    });

    // 4. Terminated -> Launched via FCM or local notification tap
    final initialMessage = await _fcm.getInitialMessage();
    if (initialMessage != null) {
      final data = Map<String, dynamic>.from(initialMessage.data);
      if (_matchesCustomerContext(data)) {
        _scheduleTerminatedRoute(data);
      }
    } else {
      final launchDetails = await _localPlugin
          .getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true &&
          launchPayload != null &&
          launchPayload.isNotEmpty) {
        final decoded = _decodeJsonMap(launchPayload);
        if (decoded != null && _matchesCustomerContext(decoded)) {
          _scheduleTerminatedRoute(decoded);
        }
      }
    }

    // 5. Request OS push permission
    final settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: true,
    );

    if (_isDisposed) return;

    if (settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional) {
      if (!kIsWeb && Platform.isIOS) {
        await _fcm.setForegroundNotificationPresentationOptions(
          alert: false,
          badge: true,
          sound: false,
        );
      }

      // Clean up legacy mistaken worker topic subscriptions on existing installs
      if (!kIsWeb) {
        unawaited(
          Future.wait([
            _fcm
                .unsubscribeFromTopic('kilinciti_workers_topic')
                .catchError((_) {}),
            _fcm
                .unsubscribeFromTopic('klinciti_workers_topic')
                .catchError((_) {}),
          ]),
        );
      }

      // Register refreshed tokens only while a validated CUSTOMER session is active
      _tokenRefreshSub = _fcm.onTokenRefresh.listen((newToken) {
        if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;
        unawaited(_registerDeviceToken(newToken, forceRegister: true));
      });

      _onMessageSub = FirebaseMessaging.onMessage.listen(
        _handleFcmForegroundMessage,
      );
    }
  }

  /// Waits for both `rootNavigatorKey` and `checkInitialAuth()` to complete
  /// before routing a cold-start push tap.
  void _scheduleTerminatedRoute(Map<String, dynamic> data, {int attempt = 0}) {
    if (_isDisposed || attempt > 12) return;

    Future.delayed(Duration(milliseconds: attempt == 0 ? 350 : 250), () {
      if (_isDisposed) return;
      final navContext = _navigatorKey.currentContext;
      final isAuth = _ref.read(isAuthenticatedProvider);

      if (navContext == null || !navContext.mounted || !isAuth) {
        _scheduleTerminatedRoute(data, attempt: attempt + 1);
        return;
      }

      _refreshStateForEvent(data);
      _routeFromData(data);
    });
  }

  Future<void> _initLocalNotifications() async {
    if (_isLocalPluginReady) return;

    final androidPlugin = _localPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _urgentChannelId,
        'Важные уведомления',
        description: 'Уведомления о заказах, оплатах и сообщениях',
        importance: Importance.max,
        enableVibration: true,
        playSound: true,
      ),
    );

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _generalChannelId,
        'Новости и акции',
        description: 'Скидки, поздравления и общие обновления Klinciti',
        importance: Importance.defaultImportance,
        enableVibration: false,
        playSound: true,
      ),
    );

    // Switch to '@drawable/ic_stat_klinciti' once you add the monochrome vector drawable
    const androidInit = AndroidInitializationSettings('@mipmap/launcher_icon');
    const iosInit = DarwinInitializationSettings();

    await _localPlugin.initialize(
      const InitializationSettings(android: androidInit, iOS: iosInit),
      onDidReceiveNotificationResponse: _onSelectNotification,
    );

    _isLocalPluginReady = true;
  }

  Map<String, dynamic>? _decodeJsonMap(dynamic raw) {
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    return null;
  }

  /// Accepts notifications targeted to CUSTOMER or unscoped broadcasts (null/empty).
  bool _matchesCustomerContext(Map<String, dynamic> data) {
    final nested = _decodeJsonMap(data['data']);
    final raw =
        (data['appContext'] ??
                data['app_context'] ??
                nested?['appContext'] ??
                nested?['app_context'])
            ?.toString()
            .trim()
            .toUpperCase();
    if (raw == null || raw.isEmpty) return true;
    return raw == _appContext;
  }

  String _currentCustomerId() {
    try {
      final user = _ref.read(currentUserProvider);
      return (user?['id'] ?? user?['user_id'] ?? user?['userId'] ?? '')
          .toString()
          .trim();
    } catch (_) {
      return '';
    }
  }

  // ==============================================================
  // LIVE RIVERPOD STATE INVALIDATION
  // ==============================================================

  void _refreshStateForEvent(Map<String, dynamic> data) {
    if (_isDisposed || !_ref.read(isAuthenticatedProvider)) return;

    final type = data['type']?.toString().trim().toUpperCase() ?? '';
    final subType = data['subType']?.toString().trim().toUpperCase() ?? '';
    final jobId = (data['jobId'] ?? data['orderId'] ?? '').toString().trim();

    if (type == 'CARD_LINKED') {
      _ref.invalidate(customerPaymentPreferencesProvider);
      _ref.invalidate(linkedCardsProvider);
      return;
    }

    if (type == 'PAYMENT' || type == 'REFUND') {
      _ref.invalidate(customerTransactionsProvider('ALL'));
      _ref.invalidate(customerTransactionsProvider('OUTGOING'));
      _ref.invalidate(customerTransactionsProvider('INCOMING'));
    }

    final shouldRefreshJob =
        jobId.isNotEmpty ||
        type.contains('JOB') ||
        type == 'PAYMENT' ||
        _jobAndReviewSubTypes.contains(subType);

    if (shouldRefreshJob) {
      invalidateCustomerJobProviders(_ref, jobId.isEmpty ? null : jobId);
      if (jobId.isNotEmpty) {
        _ref.invalidate(jobReviewStatusProvider(jobId));
      }
    }
  }

  // ==============================================================
  // AUTH BRIDGES
  // ==============================================================

  Future<void> registerTokenAfterLogin() async {
    if (_isDisposed) return;
    try {
      final fcmToken = await _fcm.getToken();
      if (fcmToken != null && fcmToken.isNotEmpty) {
        await _registerDeviceToken(fcmToken, forceRegister: true);
      }
    } catch (e) {
      log('❌ Failed to register customer FCM token after login: $e');
    }
  }

  Future<void> unregisterTokenOnLogout() async {
    try {
      final fcmToken = await _fcm.getToken();
      await _apiClient.dio.post(
        '/fcm/remove-fcm',
        data: {
          if (fcmToken != null && fcmToken.isNotEmpty) 'fcmToken': fcmToken,
          'appContext': _appContext,
        },
      );
      log('✅ Customer FCM token unregistered on logout');
    } catch (e) {
      log('⚠️ Failed to unregister customer FCM token on logout: $e');
    } finally {
      _lastRegisteredToken = null;
      _lastRegisteredUserId = null;
      _recentNotificationIds.clear();
      if (_isLocalPluginReady) {
        try {
          await _localPlugin.cancelAll();
        } catch (_) {}
      }
    }
  }

  Future<void> subscribeToUserTopics(String? mobile) async {
    if (kIsWeb) return;
    try {
      await Future.wait([
        _fcm.unsubscribeFromTopic('kilinciti_workers_topic'),
        _fcm.unsubscribeFromTopic('klinciti_workers_topic'),
      ]);
    } catch (_) {}
  }

  Future<void> unsubscribeFromTopics(String? mobile) async {
    if (kIsWeb) return;
    try {
      final topics = <String>[
        'kilinciti_workers_topic',
        'klinciti_workers_topic',
        'kilinciti_customers_topic',
        'klinciti_customers_topic',
      ];

      final legacyTopic = _buildMobileTopic(mobile);
      if (legacyTopic.isNotEmpty) {
        topics.add(legacyTopic);
        topics.add('${legacyTopic}_${_appContext.toLowerCase()}');
      }

      await Future.wait(
        topics.map((t) => _fcm.unsubscribeFromTopic(t).catchError((_) {})),
      );
    } catch (_) {}
  }

  String _buildMobileTopic(String? mobile) {
    if (mobile == null || mobile.trim().isEmpty) return '';
    final String digits = mobile.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11 &&
        (digits.startsWith('7') || digits.startsWith('8'))) {
      return 'user_${digits.substring(1)}';
    }
    return digits.isNotEmpty ? 'user_$digits' : '';
  }

  // ==============================================================
  // INCOMING EVENT PROCESSING & DEDUPLICATION
  // ==============================================================

  void _processIncomingNotification({
    required String id,
    required String title,
    required String body,
    required Map<String, dynamic> payloadData,
    bool fromSocket = false,
  }) {
    if (_isDisposed || !_isLocalPluginReady) return;
    if (!_ref.read(isAuthenticatedProvider)) return;
    if (!_matchesCustomerContext(payloadData)) return;

    // Always keep Riverpod providers synced even when native FCM displays the banner
    _refreshStateForEvent(payloadData);

    // Prevent Socket.io local banner from racing Android/iOS native FCM while backgrounded
    final isForeground =
        _isAppInForeground &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (fromSocket && !isForeground) return;

    final now = DateTime.now();
    _recentNotificationIds.removeWhere(
      (_, timestamp) => now.difference(timestamp) > _dedupeWindow,
    );

    if (_recentNotificationIds.containsKey(id)) return;
    _recentNotificationIds[id] = now;

    final type = payloadData['type']?.toString().trim().toUpperCase() ?? '';
    final sessionId =
        (payloadData['sessionId'] ??
                payloadData['chatSessionId'] ??
                payloadData['chat_session_id'] ??
                payloadData['chatId'])
            ?.toString()
            .trim();
    final partnerId =
        (payloadData['partnerId'] ??
                payloadData['senderId'] ??
                payloadData['sender_id'])
            ?.toString()
            .trim();

    // 1. Suppress OS banner if the user is already viewing this exact chat session
    final activeSessionId = _ref.read(activeChatSessionProvider);
    if (activeSessionId != null && activeSessionId.isNotEmpty) {
      final matchesActiveRoom =
          (sessionId != null &&
              sessionId.isNotEmpty &&
              activeSessionId == sessionId) ||
          (partnerId != null &&
              partnerId.isNotEmpty &&
              activeSessionId == 'new_$partnerId');
      if (matchesActiveRoom) {
        return;
      }
    }

    // 2. Fallback GoRouter route inspection
    final context = _navigatorKey.currentContext;
    if (context != null && context.mounted) {
      try {
        final router = GoRouter.of(context);
        final currentRoute = router.routerDelegate.currentConfiguration.uri
            .toString();

        if (type.contains('CHAT') &&
            sessionId != null &&
            sessionId.isNotEmpty &&
            currentRoute.contains('${AppRoutes.chatDetail}/$sessionId')) {
          return;
        }
      } catch (e) {
        log('⚠️ Route check failed, proceeding to show notification: $e');
      }
    }

    String stringifiedPayload = '{}';
    try {
      stringifiedPayload = jsonEncode(payloadData);
    } catch (_) {}

    final isUrgent =
        (payloadData['urgency']?.toString().trim().toUpperCase() ?? 'URGENT') !=
        'NORMAL';

    // Matches Android FCM native notify(gcm.n.tag, 0) for atomic deduplication
    final int notificationIntId = (!kIsWeb && Platform.isAndroid)
        ? 0
        : (id.hashCode & 0x7FFFFFFF);

    _localPlugin.show(
      notificationIntId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          isUrgent ? _urgentChannelId : _generalChannelId,
          isUrgent ? 'Важные уведомления' : 'Новости и акции',
          channelDescription: isUrgent
              ? 'Уведомления о заказах, оплатах и сообщениях'
              : 'Скидки, поздравления и общие обновления Klinciti',
          tag: id,
          color: const Color(0xFF0F172A),
          importance: isUrgent ? Importance.max : Importance.defaultImportance,
          priority: isUrgent ? Priority.high : Priority.defaultPriority,
          enableVibration: isUrgent,
          playSound: true,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: isUrgent,
          interruptionLevel: isUrgent
              ? InterruptionLevel.timeSensitive
              : InterruptionLevel.active,
        ),
      ),
      payload: stringifiedPayload,
    );
  }

  Future<void> _registerDeviceToken(
    String fcmToken, {
    bool forceRegister = false,
  }) async {
    if (_isDisposed) return;

    final cleanFcmToken = fcmToken.trim();
    if (cleanFcmToken.isEmpty) return;

    final currentUserId = _currentCustomerId();
    if (!forceRegister &&
        _lastRegisteredToken == cleanFcmToken &&
        _lastRegisteredUserId == currentUserId &&
        currentUserId.isNotEmpty) {
      return;
    }

    try {
      final jwt = await _apiClient.getToken();
      if (jwt == null || jwt.trim().isEmpty) return;

      final String deviceType = kIsWeb
          ? 'WEB'
          : (Platform.isIOS ? 'IOS' : 'ANDROID');

      await _apiClient.dio.post(
        '/fcm/save-fcm',
        data: {
          'fcmToken': cleanFcmToken,
          'deviceType': deviceType,
          'appContext': _appContext,
        },
      );

      _lastRegisteredToken = cleanFcmToken;
      _lastRegisteredUserId = currentUserId;
      log('✅ Customer FCM Token registered ($deviceType)');
    } catch (e) {
      log('❌ Customer FCM Token registration failed: $e');
    }
  }

  void _handleFcmForegroundMessage(RemoteMessage message) {
    if (_isDisposed) return;
    final data = Map<String, dynamic>.from(message.data);
    if (!_matchesCustomerContext(data)) return;

    final String? title =
        message.notification?.title ?? data['title']?.toString();
    final String? body = message.notification?.body ?? data['body']?.toString();

    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) {
      return;
    }

    final String sharedId =
        data['notificationId']?.toString() ??
        data['id']?.toString() ??
        message.messageId ??
        DateTime.now().millisecondsSinceEpoch.toString();

    _processIncomingNotification(
      id: sharedId,
      title: title ?? 'Уведомление',
      body: body ?? '',
      payloadData: data,
    );
  }

  void _handleSocketMessage(dynamic payload) {
    if (_isDisposed) return;
    try {
      final data = _decodeJsonMap(payload);
      if (data == null) return;

      final nestedData = _decodeJsonMap(data['data']) ?? const {};

      final Map<String, dynamic> mergedPayload = {
        if (data['notificationId'] != null)
          'notificationId': data['notificationId'],
        if (data['appContext'] != null) 'appContext': data['appContext'],
        if (data['app_context'] != null) 'app_context': data['app_context'],
        if (data['urgency'] != null) 'urgency': data['urgency'],
        if (data['type'] != null) 'type': data['type'],
        if (data['subType'] != null) 'subType': data['subType'],
        if (data['sessionId'] != null) 'sessionId': data['sessionId'],
        if (data['partnerId'] != null) 'partnerId': data['partnerId'],
        if (data['jobId'] != null) 'jobId': data['jobId'],
        if (data['url'] != null) 'url': data['url'],
      };

      nestedData.forEach((key, value) {
        if (value != null) {
          mergedPayload[key] = value;
        }
      });

      if (!_matchesCustomerContext(mergedPayload)) return;

      final String uniqueId =
          mergedPayload['notificationId']?.toString() ??
          data['notificationId']?.toString() ??
          data['id']?.toString() ??
          DateTime.now().millisecondsSinceEpoch.toString();

      final String title =
          data['title']?.toString() ??
          mergedPayload['title']?.toString() ??
          'Уведомление';
      final String body =
          data['body']?.toString() ??
          data['message']?.toString() ??
          mergedPayload['body']?.toString() ??
          '';

      _processIncomingNotification(
        id: uniqueId,
        title: title,
        body: body,
        payloadData: mergedPayload,
        fromSocket: true,
      );
    } catch (e) {
      log('❌ Customer Socket Payload Parse Error: $e');
    }
  }

  void _onSelectNotification(NotificationResponse response) {
    final rawPayload = response.payload;
    if (rawPayload == null || rawPayload.isEmpty) return;

    final map = _decodeJsonMap(rawPayload);
    if (map == null || !_matchesCustomerContext(map)) return;

    _refreshStateForEvent(map);
    _routeFromData(map);
  }

  // ==============================================================
  // DEEP LINK & NOTIFICATION TAP ROUTER (Shell-Branch Safe)
  // ==============================================================
  void _routeFromData(Map<String, dynamic> data) {
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    final type = data['type']?.toString().trim().toUpperCase() ?? '';
    final sessionId =
        (data['sessionId'] ??
                data['chatSessionId'] ??
                data['chat_session_id'] ??
                data['chatId'])
            ?.toString()
            .trim();
    final partnerId =
        (data['partnerId'] ?? data['senderId'] ?? data['sender_id'])
            ?.toString()
            .trim();
    final jobId = (data['jobId'] ?? data['orderId'])?.toString().trim();
    final rawUrl = data['url']?.toString().trim() ?? '';

    // 1. Direct Chat Room Navigation
    if (sessionId != null && sessionId.isNotEmpty) {
      final uri = Uri(
        path: '${AppRoutes.chatDetail}/$sessionId',
        queryParameters: {
          if (partnerId != null && partnerId.isNotEmpty) 'partnerId': partnerId,
        },
      );
      context.push(uri.toString());
      return;
    }

    // 2. Direct Job Detail Navigation
    if (jobId != null && jobId.isNotEmpty) {
      context.push('${AppRoutes.jobDetail}/$jobId');
      return;
    }

    // 3. Payment / Card Notifications
    if (type == 'CARD_LINKED') {
      context.push(AppRoutes.paymentMethods);
      return;
    }
    if (type == 'PAYMENT' || type == 'REFUND') {
      context.push(AppRoutes.customerTransactions);
      return;
    }

    // 4. Parse backend `url` field safely via Uri
    if (rawUrl.isNotEmpty) {
      final parsedUri = Uri.tryParse(rawUrl);
      final path = parsedUri?.path ?? rawUrl;
      final segments = parsedUri?.pathSegments ?? const <String>[];

      if (_shellBranchPaths.contains(path)) {
        context.go(path == '/' ? '/home' : rawUrl);
        return;
      }
      if (path.startsWith('${AppRoutes.jobDetail}/') && segments.length >= 3) {
        context.push('${AppRoutes.jobDetail}/${segments[2]}');
        return;
      }
      if (segments.length >= 2 &&
          segments[0] == 'jobs' &&
          segments[1] != 'detail' &&
          segments[1] != 'list' &&
          segments[1] != 'create') {
        context.push('${AppRoutes.jobDetail}/${segments[1]}');
        return;
      }
      if (path.startsWith('${AppRoutes.chatDetail}/') && segments.length >= 3) {
        context.push(rawUrl);
        return;
      }
      if (segments.length >= 2 && segments[0] == 'chat') {
        final parsedSessionId = segments[1];
        final parsedPartnerId = segments.length >= 3
            ? segments[2]
            : (parsedUri?.queryParameters['partnerId'] ?? '');
        final uri = Uri(
          path: '${AppRoutes.chatDetail}/$parsedSessionId',
          queryParameters: {
            if (parsedPartnerId.isNotEmpty) 'partnerId': parsedPartnerId,
          },
        );
        context.push(uri.toString());
        return;
      }
      if (segments.length >= 2 && segments[0] == 'chat-detail') {
        context.push('${AppRoutes.chatDetail}/${segments[1]}');
        return;
      }
      if (rawUrl.startsWith('/') && !rawUrl.startsWith('//')) {
        context.push(rawUrl);
        return;
      }
    }

    // 5. Fallback by Notification Type
    if (type.contains('CHAT')) {
      context.go(AppRoutes.chatList);
    } else if (type.contains('JOB')) {
      context.go(AppRoutes.jobs);
    } else {
      context.push(AppRoutes.notifications);
    }
  }
}
