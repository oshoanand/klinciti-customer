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

// ==========================================
// 1. GLOBAL AUTH STATE
// ==========================================
final isAuthenticatedProvider = StateProvider<bool>((ref) => false);
final currentUserProvider = StateProvider<Map<String, dynamic>?>((ref) => null);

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
        _ref.read(currentUserProvider.notifier).state = userData;
        _ref.read(isAuthenticatedProvider.notifier).state = true;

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
        data: {'identifier': identifier.trim(), 'password': password},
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
        data: exchangePayload,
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

  Future<void> saveSession(Map<String, dynamic> data) async {
    final payload = data['data'] is Map
        ? Map<String, dynamic>.from(data['data'] as Map)
        : data;

    final String token = (payload['accessToken'] ?? payload['token'] ?? '')
        .toString()
        .trim();
    final Map<String, dynamic>? userObject = payload['user'] is Map
        ? Map<String, dynamic>.from(payload['user'] as Map)
        : null;
    final String userId = (userObject?['id'] ?? payload['userId'] ?? '')
        .toString()
        .trim();

    if (token.isEmpty || userId.isEmpty) {
      throw ApiException('Сервер не вернул токен или ID пользователя');
    }

    await Future.wait([
      _api.storage.write(key: _jwtKey, value: token),
      _api.storage.write(key: _userIdKey, value: userId),
      if (userObject != null)
        _api.storage.write(key: _userDataKey, value: jsonEncode(userObject)),
    ]);

    if (userObject != null) {
      _ref.read(currentUserProvider.notifier).state = userObject;
    }
    _ref.read(isAuthenticatedProvider.notifier).state = true;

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

    _ref.read(isAuthenticatedProvider.notifier).state = false;
    _ref.read(currentUserProvider.notifier).state = null;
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
