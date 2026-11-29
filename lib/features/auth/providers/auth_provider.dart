import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/socket/socket_service.dart';
import '../../chat/providers/active_chat_provider.dart';
import '../data/auth_repository.dart';

// ==========================================
// 1. GLOBAL AUTH STATE
// ==========================================
final isAuthenticatedProvider = StateProvider<bool>((ref) => false);
final currentUserProvider = StateProvider<Map<String, dynamic>?>((ref) => null);

/// Incremented on every login, account switch, or logout so user-scoped
/// providers (chat, jobs, notifications) automatically dispose and refetch
/// without introducing circular imports.
final authSessionEpochProvider = StateProvider<int>((ref) => 0);

/// True when an OAuth user still needs to verify a phone number or accept terms.
final requiresOAuthOnboardingProvider = Provider<bool>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return false;
  return user['oauth_completed'] == false;
});

// ==========================================
// 2. AUTH CONTROLLER PROVIDER
// ==========================================
final authControllerProvider = Provider<AuthController>((ref) {
  return AuthController(ref.watch(apiClientProvider), ref);
});

// ==========================================
// 3. AUTH CONTROLLER IMPLEMENTATION
// ==========================================
class AuthController {
  static const String _jwtKey = StorageKeys.jwtToken;
  static const String _userIdKey = StorageKeys.userId;
  static const String _userDataKey = StorageKeys.userData;

  final ApiClient _api;
  final Ref _ref;

  AuthController(this._api, this._ref);

  void _debugLog(String message) {
    if (kDebugMode) {
      log(message, name: 'AuthController');
    }
  }

  void _bumpSessionEpoch() {
    _ref.read(authSessionEpochProvider.notifier).state++;
  }

  bool _isValidCustomerSessionUser(Map<String, dynamic> userData) {
    final activeRole = (userData['activeRole'] ?? userData['role'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    if (activeRole == kAppContext) return true;

    final rawRoles = userData['roles'];
    if (rawRoles is List) {
      final hasCustomer = rawRoles.any(
        (r) => r?.toString().trim().toUpperCase() == kAppContext,
      );
      if (hasCustomer && activeRole.isEmpty) return true;
    }
    return false;
  }

  Future<void> checkInitialAuth() async {
    try {
      final results = await Future.wait([
        _api.storage.read(key: _jwtKey),
        _api.storage.read(key: _userIdKey),
        _api.storage.read(key: _userDataKey),
      ]);

      final token = results[0];
      final userId = results[1];
      final userDataStr = results[2];

      if (token != null &&
          token.isNotEmpty &&
          userId != null &&
          userId.isNotEmpty &&
          userDataStr != null &&
          userDataStr.isNotEmpty) {
        final decoded = jsonDecode(userDataStr);
        if (decoded is! Map) {
          throw const FormatException('Corrupt user_data format');
        }

        final userData = Map<String, dynamic>.from(decoded);
        if (!_isValidCustomerSessionUser(userData)) {
          _debugLog(
            '⚠️ Stored session does not match $kAppContext role; clearing.',
          );
          await clearSession();
          return;
        }

        _ref.read(currentUserProvider.notifier).state = userData;
        _ref.read(isAuthenticatedProvider.notifier).state = true;
        _bumpSessionEpoch();

        unawaited(_initRealtimeServices(userId));
      } else {
        await clearSession();
      }
    } catch (e) {
      _debugLog('⚠️ Initial auth check failed, clearing corrupt session: $e');
      await clearSession();
    }
  }

  Future<void> login(String identifier, String password) async {
    try {
      final response = await _api.dio.post(
        '/auth/login',
        data: {
          'identifier': identifier.trim(),
          'password': password,
          'appContext': kAppContext,
        },
      );

      if (response.data is! Map) {
        throw ApiException('Некорректный ответ сервера при входе');
      }

      await saveSession(Map<String, dynamic>.from(response.data as Map));
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// Exchanges a provider OAuth code with Fastify and establishes the session.
  /// Returns true if the backend flagged `requiresOnboarding`.
  Future<bool> exchangeOAuth(Map<String, dynamic> exchangePayload) async {
    try {
      final response = await _api.dio.post(
        '/auth/oauth/exchange',
        data: <String, dynamic>{...exchangePayload, 'appContext': kAppContext},
      );

      if (response.data is! Map) {
        throw ApiException('Некорректный ответ сервера при OAuth-входе');
      }

      final data = Map<String, dynamic>.from(response.data as Map);
      await saveSession(data);

      return data['requiresOnboarding'] == true;
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException.fromDioException(e);
    }
  }

  /// Activates a session from a typed [AuthSessionResult] returned by [AuthRepository].
  Future<void> saveAuthSession(AuthSessionResult result) async {
    final token = (result.token ?? '').trim();
    final userId = (result.userId ?? result.user?['id']?.toString() ?? '')
        .trim();

    if (token.isEmpty || userId.isEmpty) {
      throw ApiException('Сервер не вернул токен или ID пользователя');
    }

    final normalizedUser = <String, dynamic>{
      ...?result.user,
      'id': userId,
      'role': result.activeRole,
      'activeRole': result.activeRole,
      'roles': result.roles,
    };

    await _applyNewSession(
      token: token,
      userId: userId,
      userObject: normalizedUser,
    );
  }

  Future<void> saveSession(Map<String, dynamic> data) async {
    final payload = data['data'] is Map
        ? Map<String, dynamic>.from(data['data'] as Map)
        : data;

    final String token = (payload['accessToken'] ?? payload['token'] ?? '')
        .toString()
        .trim();
    final Map<String, dynamic>? rawUser = payload['user'] is Map
        ? Map<String, dynamic>.from(payload['user'] as Map)
        : null;
    final String userId = (rawUser?['id'] ?? payload['userId'] ?? '')
        .toString()
        .trim();

    if (token.isEmpty || userId.isEmpty) {
      throw ApiException('Сервер не вернул токен или ID пользователя');
    }

    final activeRole =
        (payload['activeRole'] ??
                rawUser?['activeRole'] ??
                rawUser?['role'] ??
                kAppContext)
            .toString()
            .trim()
            .toUpperCase();

    final Map<String, dynamic> userObject = <String, dynamic>{
      ...?rawUser,
      'id': userId,
      'role': activeRole,
      'activeRole': activeRole,
      if (rawUser?['roles'] == null) 'roles': [activeRole],
    };

    await _applyNewSession(
      token: token,
      userId: userId,
      userObject: userObject,
    );
  }

  /// Persists credentials first, tears down any previous user's socket/chat
  /// state, then publishes the new user and bumps [authSessionEpochProvider].
  Future<void> _applyNewSession({
    required String token,
    required String userId,
    required Map<String, dynamic> userObject,
  }) async {
    final previousUserId = _ref.read(currentUserProvider)?['id']?.toString();
    if (previousUserId != null && previousUserId != userId) {
      _ref.read(socketServiceProvider).disconnect();
    }

    await Future.wait([
      _api.storage.write(key: _jwtKey, value: token),
      _api.storage.write(key: _userIdKey, value: userId),
      _api.storage.write(key: _userDataKey, value: jsonEncode(userObject)),
    ]);

    _ref.read(activeChatSessionProvider.notifier).state = null;
    _ref.read(currentUserProvider.notifier).state = userObject;
    _ref.read(isAuthenticatedProvider.notifier).state = true;
    _bumpSessionEpoch();

    unawaited(_initRealtimeServices(userId));
  }

  /// Keeps Riverpod state and secure storage in sync after profile/avatar edits.
  Future<void> updateCurrentUser(Map<String, dynamic> updatedFields) async {
    final current = _ref.read(currentUserProvider) ?? <String, dynamic>{};
    final merged = <String, dynamic>{...current, ...updatedFields};

    _ref.read(currentUserProvider.notifier).state = merged;
    await _api.storage.write(key: _userDataKey, value: jsonEncode(merged));
  }

  Future<void> logout(BuildContext context) async {
    try {
      final currentUser = _ref.read(currentUserProvider);
      final notifService = _ref.read(notificationServiceProvider);

      await notifService.unregisterTokenOnLogout();

      final mobile = currentUser?['mobile']?.toString();
      if (mobile != null && mobile.isNotEmpty) {
        await notifService.unsubscribeFromTopics(mobile);
      }
    } catch (e) {
      _debugLog('⚠️ FCM logout cleanup error (ignored): $e');
    } finally {
      await clearSession();

      if (context.mounted) {
        context.go('/home');
      }
    }
  }

  Future<void> clearSession() async {
    _ref.read(socketServiceProvider).disconnect();

    await Future.wait([
      _api.storage.delete(key: _jwtKey),
      _api.storage.delete(key: _userIdKey),
      _api.storage.delete(key: _userDataKey),
    ]);

    _ref.read(activeChatSessionProvider.notifier).state = null;
    _ref.read(isAuthenticatedProvider.notifier).state = false;
    _ref.read(currentUserProvider.notifier).state = null;
    _bumpSessionEpoch();
  }

  Future<void> _initRealtimeServices(String userId) async {
    await Future.wait([
      _ref
          .read(notificationServiceProvider)
          .registerTokenAfterLogin()
          .catchError((Object e) {
            _debugLog('⚠️ FCM token registration skipped: $e');
          }),
      _ref.read(socketServiceProvider).connect(userId).catchError((Object e) {
        _debugLog('⚠️ Socket connection skipped: $e');
      }),
    ]);
  }
}
