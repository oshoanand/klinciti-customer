import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

enum OAuthProviderType {
  yandex,
  vk,
  mailRu;

  /// Exact enum value expected by Fastify POST /api/auth/oauth/exchange
  String get apiValue {
    switch (this) {
      case OAuthProviderType.yandex:
        return 'YANDEX';
      case OAuthProviderType.vk:
        return 'VK';
      case OAuthProviderType.mailRu:
        return 'MAIL_RU';
    }
  }

  String get displayName {
    switch (this) {
      case OAuthProviderType.yandex:
        return 'Яндекс';
      case OAuthProviderType.vk:
        return 'ВКонтакте';
      case OAuthProviderType.mailRu:
        return 'Mail.ru';
    }
  }
}

class OAuthCancelledException implements Exception {
  const OAuthCancelledException();
}

class OAuthAuthorizationResult {
  final OAuthProviderType provider;
  final String code;
  final String redirectUri;
  final String codeVerifier;
  final String? deviceId;
  final String state;

  const OAuthAuthorizationResult({
    required this.provider,
    required this.code,
    required this.redirectUri,
    required this.codeVerifier,
    required this.state,
    this.deviceId,
  });

  Map<String, dynamic> toExchangePayload({bool termsAccepted = true}) {
    return <String, dynamic>{
      'provider': provider.apiValue,
      'code': code,
      'redirectUri': redirectUri,
      'codeVerifier': codeVerifier,
      'state': state,
      'termsAccepted': termsAccepted,
      if (deviceId != null && deviceId!.isNotEmpty) 'deviceId': deviceId,
    };
  }
}

final oauthServiceProvider = Provider<OAuthService>((ref) => OAuthService());

class OAuthService {
  static const String _yandexClientId = String.fromEnvironment(
    'YANDEX_CLIENT_ID',
  );
  static const String _yandexRedirectUri = String.fromEnvironment(
    'YANDEX_REDIRECT_URI',
    defaultValue: 'klinciti://oauth/yandex',
  );

  static const String _vkClientId = String.fromEnvironment('VK_ID_CLIENT_ID');
  static const String _vkRedirectUri = String.fromEnvironment(
    'VK_ID_REDIRECT_URI',
  );

  final Random _secureRandom = Random.secure();

  Future<OAuthAuthorizationResult> authenticate(
    OAuthProviderType provider,
  ) async {
    final codeVerifier = _randomBase64Url(48);
    final codeChallenge = _sha256Base64Url(codeVerifier);
    final state = _randomBase64Url(24);

    final String redirectUri;
    final Uri authUri;

    if (provider == OAuthProviderType.yandex) {
      if (_yandexClientId.trim().isEmpty) {
        throw StateError('YANDEX_CLIENT_ID не задан в --dart-define-from-file');
      }
      redirectUri = _yandexRedirectUri.trim();
      authUri = Uri.https('oauth.yandex.ru', '/authorize', {
        'response_type': 'code',
        'client_id': _yandexClientId.trim(),
        'redirect_uri': redirectUri,
        'code_challenge': codeChallenge,
        'code_challenge_method': 'S256',
        'state': state,
        'scope': 'login:info login:email login:default_phone login:avatar',
      });
    } else {
      if (_vkClientId.trim().isEmpty) {
        throw StateError('VK_ID_CLIENT_ID не задан в --dart-define-from-file');
      }
      redirectUri = _vkRedirectUri.trim().isNotEmpty
          ? _vkRedirectUri.trim()
          : 'vk${_vkClientId.trim()}://vk.ru/blank.html';

      authUri = Uri.https('id.vk.ru', '/authorize', {
        'response_type': 'code',
        'client_id': _vkClientId.trim(),
        'redirect_uri': redirectUri,
        'code_challenge': codeChallenge,
        'code_challenge_method': 'S256',
        'state': state,
        'scope': 'vkid.personal_info email phone',
        'provider': provider == OAuthProviderType.mailRu ? 'mail_ru' : 'vkid',
      });
    }

    final callbackScheme = Uri.parse(redirectUri).scheme;
    if (callbackScheme.isEmpty) {
      throw StateError('Некорректный redirectUri: $redirectUri');
    }

    final String resultUrl;
    try {
      resultUrl = await FlutterWebAuth2.authenticate(
        url: authUri.toString(),
        callbackUrlScheme: callbackScheme,
      );
    } on PlatformException catch (e) {
      final code = e.code.toUpperCase();
      final msg = (e.message ?? '').toLowerCase();
      if (code.contains('CANCEL') || msg.contains('cancel')) {
        throw const OAuthCancelledException();
      }
      rethrow;
    }

    final callbackUri = Uri.parse(resultUrl);
    final params = callbackUri.queryParameters;

    final error = params['error'];
    if (error != null && error.isNotEmpty) {
      if (error == 'access_denied') {
        throw const OAuthCancelledException();
      }
      throw Exception(params['error_description'] ?? error);
    }

    // CSRF verification
    if (params['state'] != state) {
      throw Exception('Ошибка проверки безопасности OAuth (state mismatch)');
    }

    final code = params['code']?.trim() ?? '';
    if (code.isEmpty) {
      throw Exception('Сервис авторизации не вернул код подтверждения');
    }

    final deviceId = params['device_id']?.trim();
    if (provider != OAuthProviderType.yandex &&
        (deviceId == null || deviceId.isEmpty)) {
      throw Exception('VK ID не вернул device_id');
    }

    return OAuthAuthorizationResult(
      provider: provider,
      code: code,
      redirectUri: redirectUri,
      codeVerifier: codeVerifier,
      deviceId: deviceId,
      state: state,
    );
  }

  String _randomBase64Url(int byteLength) {
    final bytes = List<int>.generate(
      byteLength,
      (_) => _secureRandom.nextInt(256),
    );
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  String _sha256Base64Url(String input) {
    final digest = sha256.convert(utf8.encode(input));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }
}
