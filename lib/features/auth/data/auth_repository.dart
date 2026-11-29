import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';

typedef JsonMap = Map<String, dynamic>;

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(apiClientProvider));
});

/// Unified response returned by `/auth/login`, `/auth/verify-otp`,
/// `/auth/oauth/exchange`, and `/auth/activate-role`.
class AuthSessionResult {
  final String? token;
  final String activeRole;
  final List<String> roles;
  final bool needsVerification;
  final String? verificationMethod; // 'email' | 'mobile'
  final bool requiresOnboarding;
  final String? userId;
  final String? message;
  final JsonMap? user;

  const AuthSessionResult({
    this.token,
    this.activeRole = kAppContext,
    this.roles = const [kAppContext],
    this.needsVerification = false,
    this.verificationMethod,
    this.requiresOnboarding = false,
    this.userId,
    this.message,
    this.user,
  });

  bool get isAuthenticated =>
      !needsVerification && token != null && token!.isNotEmpty;

  factory AuthSessionResult.fromJson(JsonMap json) {
    final userMap = json['user'] is Map
        ? JsonMap.from(json['user'] as Map)
        : null;

    final rawRoles = userMap?['roles'] ?? json['roles'];
    final parsedRoles = rawRoles is List
        ? rawRoles
              .map((e) => e?.toString().trim().toUpperCase() ?? '')
              .where((e) => e.isNotEmpty)
              .toList()
        : <String>[kAppContext];

    final activeRole =
        (json['activeRole'] ??
                userMap?['activeRole'] ??
                userMap?['role'] ??
                kAppContext)
            .toString()
            .trim()
            .toUpperCase();

    return AuthSessionResult(
      token: json['token']?.toString().trim(),
      activeRole: activeRole,
      roles: parsedRoles.isNotEmpty ? parsedRoles : const [kAppContext],
      needsVerification:
          json['needsVerification'] == true ||
          userMap?['needsVerification'] == true,
      verificationMethod: json['method']?.toString().trim(),
      requiresOnboarding: json['requiresOnboarding'] == true,
      userId: (userMap?['id'] ?? json['id'] ?? json['userId'])?.toString(),
      message: json['message']?.toString(),
      user: userMap,
    );
  }
}

/// Response returned by `POST /auth/register` (handles both new users and
/// verified Workers adding the Customer role on the same mobile/email).
class RegisterResult {
  final String userId;
  final String role;
  final bool isRoleUpgrade;
  final String message;

  const RegisterResult({
    required this.userId,
    required this.role,
    required this.isRoleUpgrade,
    required this.message,
  });

  factory RegisterResult.fromJson(JsonMap json) {
    return RegisterResult(
      userId: (json['userId'] ?? json['id'] ?? '').toString(),
      role: (json['role'] ?? kAppContext).toString().toUpperCase(),
      isRoleUpgrade: json['isRoleUpgrade'] == true,
      message:
          json['message']?.toString() ?? 'Регистрация успешна. Код отправлен.',
    );
  }
}

class OtpDispatchResult {
  final String message;
  final int cooldownSeconds;

  const OtpDispatchResult({required this.message, this.cooldownSeconds = 50});

  factory OtpDispatchResult.fromJson(JsonMap json) {
    final cd = json['cooldownSeconds'] is num
        ? (json['cooldownSeconds'] as num).toInt()
        : int.tryParse(json['cooldownSeconds']?.toString() ?? '') ?? 50;
    return OtpDispatchResult(
      message: json['message']?.toString() ?? 'Код подтверждения отправлен',
      cooldownSeconds: cd,
    );
  }
}

class AuthRepository {
  final ApiClient _api;

  AuthRepository(this._api);

  JsonMap _asMap(dynamic raw) {
    if (raw is JsonMap) return raw;
    if (raw is Map) return JsonMap.from(raw);
    return <String, dynamic>{};
  }

  // ==========================================
  // 1. LOGIN & REGISTRATION (APP-CONTEXT SCOPED)
  // ==========================================

  /// POST /api/auth/login
  /// Throws `ApiException` with `isRoleNotEnabled == true` if a Worker-only
  /// account tries to log into the Customer app.
  Future<AuthSessionResult> login({
    required String identifier,
    required String password,
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/login',
        data: {
          'identifier': identifier.trim(),
          'password': password,
          'appContext': kAppContext,
        },
      );
      final result = AuthSessionResult.fromJson(_asMap(response.data));
      if (result.isAuthenticated) {
        await persistSession(result);
      }
      return result;
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/register
  /// Creates a new Customer account OR starts OTP-verified role upgrade
  /// when an existing verified Worker registers with the same phone/email.
  Future<RegisterResult> register({
    required String firstName,
    required String lastName,
    String? middleName,
    required String identifier,
    required String password,
    bool termsAccepted = true,
  }) async {
    try {
      final cleanMiddle = middleName?.trim();
      final response = await _api.dio.post(
        '/auth/register',
        data: {
          'firstName': firstName.trim(),
          'lastName': lastName.trim(),
          if (cleanMiddle != null && cleanMiddle.isNotEmpty)
            'middleName': cleanMiddle,
          'identifier': identifier.trim(),
          'password': password,
          'termsAccepted': termsAccepted,
          'role': kAppContext,
        },
      );
      return RegisterResult.fromJson(_asMap(response.data));
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/verify-otp
  /// Supports `AUTH`, `REGISTER` (including role upgrade), and `RESET`.
  Future<AuthSessionResult> verifyOtp({
    required String identifier,
    required String otp,
    String context = 'AUTH',
  }) async {
    try {
      final normalizedContext = context.trim().toUpperCase();
      final response = await _api.dio.post(
        '/auth/verify-otp',
        data: {
          'identifier': identifier.trim(),
          'otp': otp.trim(),
          'context': normalizedContext,
          'appContext': kAppContext,
        },
      );
      final result = AuthSessionResult.fromJson(_asMap(response.data));
      if (normalizedContext != 'RESET' && result.isAuthenticated) {
        await persistSession(result);
      }
      return result;
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/resend-otp
  Future<OtpDispatchResult> resendOtp({
    required String identifier,
    String context = 'AUTH',
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/resend-otp',
        data: {
          'identifier': identifier.trim(),
          'context': context.trim().toUpperCase(),
        },
      );
      return OtpDispatchResult.fromJson(_asMap(response.data));
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/activate-role
  /// Activates CUSTOMER capability for an already authenticated session.
  Future<AuthSessionResult> activateCustomerRole({
    String? firstName,
    String? middleName,
    String? lastName,
    bool termsAccepted = true,
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/activate-role',
        data: {
          'targetRole': kAppContext,
          'termsAccepted': termsAccepted,
          if (firstName != null && firstName.trim().isNotEmpty)
            'firstName': firstName.trim(),
          if (middleName != null && middleName.trim().isNotEmpty)
            'middleName': middleName.trim(),
          if (lastName != null && lastName.trim().isNotEmpty)
            'lastName': lastName.trim(),
        },
      );
      final result = AuthSessionResult.fromJson(_asMap(response.data));
      if (result.isAuthenticated) {
        await persistSession(result);
      }
      return result;
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  // ==========================================
  // 2. OAUTH (YANDEX ID, VK ID, MAIL.RU)
  // ==========================================

  /// POST /api/auth/oauth/exchange
  Future<AuthSessionResult> exchangeOAuthCode({
    required String provider,
    required String code,
    required String redirectUri,
    String? codeVerifier,
    String? deviceId,
    String? state,
    bool? termsAccepted,
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/oauth/exchange',
        data: {
          'provider': provider,
          'code': code,
          'redirectUri': redirectUri,
          'appContext': kAppContext,
          if (codeVerifier != null) 'codeVerifier': codeVerifier,
          if (deviceId != null) 'deviceId': deviceId,
          if (state != null) 'state': state,
          if (termsAccepted != null) 'termsAccepted': termsAccepted,
        },
      );
      final result = AuthSessionResult.fromJson(_asMap(response.data));
      if (result.isAuthenticated) {
        await persistSession(result);
      }
      return result;
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/oauth/send-phone-otp
  Future<OtpDispatchResult> sendOAuthPhoneOtp(String mobile) async {
    try {
      final response = await _api.dio.post(
        '/auth/oauth/send-phone-otp',
        data: {'mobile': mobile.trim()},
      );
      return OtpDispatchResult.fromJson(_asMap(response.data));
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// PATCH /api/auth/oauth/complete
  Future<JsonMap> completeOAuthOnboarding({
    String? mobile,
    String? otp,
    required bool termsAccepted,
  }) async {
    try {
      final response = await _api.dio.patch(
        '/auth/oauth/complete',
        data: {
          'termsAccepted': termsAccepted,
          if (mobile != null && mobile.trim().isNotEmpty)
            'mobile': mobile.trim(),
          if (otp != null && otp.trim().isNotEmpty) 'otp': otp.trim(),
        },
      );
      final data = _asMap(response.data);
      final user = data['user'] is Map
          ? JsonMap.from(data['user'] as Map)
          : data;
      await _persistUserOnly(user);
      return user;
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  // ==========================================
  // 3. PASSWORD RESET & SECONDARY CONTACT LINKING
  // ==========================================

  /// POST /api/auth/forgot-password
  Future<String> forgotPassword(String identifier) async {
    try {
      final response = await _api.dio.post(
        '/auth/forgot-password',
        data: {'identifier': identifier.trim()},
      );
      return _asMap(response.data)['message']?.toString() ??
          'Код для сброса пароля отправлен';
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/reset-password
  Future<String> resetPassword({
    required String identifier,
    required String otp,
    required String newPassword,
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/reset-password',
        data: {
          'identifier': identifier.trim(),
          'otp': otp.trim(),
          'newPassword': newPassword,
        },
      );
      return _asMap(response.data)['message']?.toString() ??
          'Пароль успешно изменен';
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/request-profile-otp
  Future<String> requestProfileOtp({
    required String secondaryIdentifier,
    required String missingMethod, // 'email' | 'phone'
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/request-profile-otp',
        data: {
          'secondaryIdentifier': secondaryIdentifier.trim(),
          'missingMethod': missingMethod,
        },
      );
      return _asMap(response.data)['message']?.toString() ?? 'Код отправлен';
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// POST /api/auth/verify-profile-otp
  Future<String> verifyProfileOtp({
    required String secondaryIdentifier,
    required String missingMethod, // 'email' | 'phone'
    required String otp,
  }) async {
    try {
      final response = await _api.dio.post(
        '/auth/verify-profile-otp',
        data: {
          'secondaryIdentifier': secondaryIdentifier.trim(),
          'missingMethod': missingMethod,
          'otp': otp.trim(),
        },
      );
      return _asMap(response.data)['message']?.toString() ??
          'Контакт успешно подтвержден';
    } catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  // ==========================================
  // 4. LOCAL SECURE SESSION STORAGE
  // ==========================================

  Future<void> persistSession(AuthSessionResult session) async {
    final writes = <Future<void>>[];

    if (session.token != null && session.token!.isNotEmpty) {
      writes.add(_api.saveToken(session.token!));
    }
    if (session.userId != null && session.userId!.isNotEmpty) {
      writes.add(
        _api.storage.write(key: StorageKeys.userId, value: session.userId),
      );
    }
    if (session.user != null) {
      writes.add(
        _api.storage.write(
          key: StorageKeys.userData,
          value: jsonEncode(session.user),
        ),
      );
    }

    await Future.wait(writes);
  }

  Future<void> _persistUserOnly(JsonMap user) async {
    final id = user['id']?.toString();
    await Future.wait([
      if (id != null && id.isNotEmpty)
        _api.storage.write(key: StorageKeys.userId, value: id),
      _api.storage.write(key: StorageKeys.userData, value: jsonEncode(user)),
    ]);
  }

  Future<String?> readStoredToken() => _api.getToken();

  Future<JsonMap?> readStoredUser() async {
    try {
      final raw = await _api.storage.read(key: StorageKeys.userData);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map ? JsonMap.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> logout() => _api.clearSession();
}
